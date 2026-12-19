import SwiftUI
import AVFoundation

@MainActor
final class FSKModemEngine: ObservableObject {
    @Published var txText = "HELLO IOS"
    @Published var rxText = ""
    @Published var isListening = false
    @Published var isTransmitting = false
    @Published var status = "Idle (1200Hz = 0, 2200Hz = 1, 20 bps)"

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let markFreq: Float = 2200
    private let spaceFreq: Float = 1200
    private let bitDuration: Double = 0.05
    private var rxBits: [Int] = []
    private var sampleAccum: [Float] = []

    func transmit() {
        guard !txText.isEmpty, !isTransmitting else { return }
        isTransmitting = true
        status = "Transmitting FSK packet..."

        let sr = 44100.0
        let samplesPerBit = Int(sr * bitDuration)
        var bits: [Int] = [1, 0, 1, 0, 1, 1, 1, 0] // preamble sync byte 0xAE
        for byte in txText.utf8 {
            for b in (0..<8).reversed() {
                bits.append(Int((byte >> b) & 1))
            }
        }
        bits.append(contentsOf: [0, 0, 0, 0, 0, 0, 0, 0]) // terminator

        let totalSamples = bits.count * samplesPerBit
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(totalSamples)) else {
            isTransmitting = false
            return
        }
        buffer.frameLength = AVAudioFrameCount(totalSamples)
        let ch = buffer.floatChannelData![0]
        var phase = 0.0

        for (bi, bit) in bits.enumerated() {
            let freq = Double(bit == 1 ? markFreq : spaceFreq)
            let offset = bi * samplesPerBit
            for i in 0..<samplesPerBit {
                ch[offset + i] = Float(sin(phase) * 0.4)
                phase += 2.0 * .pi * freq / sr
            }
        }

        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
            try AVAudioSession.sharedInstance().setActive(true)
            if !engine.attachedNodes.contains(player) {
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
            }
            if !engine.isRunning { try engine.start() }
            player.play()
            player.scheduleBuffer(buffer) { [weak self] in
                Task { @MainActor in
                    self?.isTransmitting = false
                    self?.status = "Transmission complete (\(bits.count) bits)"
                }
            }
        } catch {
            isTransmitting = false
            status = "TX Error: \(error.localizedDescription)"
        }
    }

    func toggleListen() {
        isListening ? stopListening() : startListening()
    }

    private func startListening() {
        rxBits.removeAll()
        sampleAccum.removeAll()
        rxText = ""
        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
            try AVAudioSession.sharedInstance().setActive(true)
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            let sr = Float(format.sampleRate > 0 ? format.sampleRate : 44100)
            let spb = Int(Double(sr) * bitDuration)

            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                guard let self, let ptr = buffer.floatChannelData?[0] else { return }
                let arr = Array(UnsafeBufferPointer(start: ptr, count: Int(buffer.frameLength)))
                Task { @MainActor in
                    self.sampleAccum.append(contentsOf: arr)
                    while self.sampleAccum.count >= spb {
                        let chunk = Array(self.sampleAccum.prefix(spb))
                        self.sampleAccum.removeFirst(spb)
                        let pMark = DSPHelpers.goertzelPower(samples: chunk, targetFreq: self.markFreq, sampleRate: sr)
                        let pSpace = DSPHelpers.goertzelPower(samples: chunk, targetFreq: self.spaceFreq, sampleRate: sr)
                        if max(pMark, pSpace) > 2.5 {
                            self.rxBits.append(pMark > pSpace ? 1 : 0)
                            self.decodeBuffer()
                        }
                    }
                }
            }
            if !engine.isRunning { try engine.start() }
            isListening = true
            status = "Listening for acoustic FSK..."
        } catch {
            status = "RX Error: \(error.localizedDescription)"
        }
    }

    private func stopListening() {
        engine.inputNode.removeTap(onBus: 0)
        isListening = false
        status = "Stopped listening"
    }

    private func decodeBuffer() {
        let sync: [Int] = [1, 0, 1, 0, 1, 1, 1, 0]
        guard rxBits.count >= 16 else { return }
        for start in 0...(rxBits.count - 8) {
            if Array(rxBits[start..<(start + 8)]) == sync {
                let payloadStart = start + 8
                let availableBytes = (rxBits.count - payloadStart) / 8
                var bytes: [UInt8] = []
                for i in 0..<availableBytes {
                    var val: UInt8 = 0
                    for b in 0..<8 {
                        val = (val << 1) | UInt8(rxBits[payloadStart + i * 8 + b])
                    }
                    if val == 0 { break }
                    if val >= 32 && val <= 126 { bytes.append(val) }
                }
                if let str = String(bytes: bytes, encoding: .utf8), !str.isEmpty {
                    rxText = str
                }
                break
            }
        }
    }
}

struct AcousticModemView: View {
    @StateObject private var modem = FSKModemEngine()

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("Air-gapped sound modem: send short ASCII text between devices over speaker & mic using Binary FSK + Goertzel decoding.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Transmit Message").font(.caption).foregroundStyle(.secondary)
                    TextField("Message", text: $modem.txText)
                        .textFieldStyle(.roundedBorder)
                    Button(action: modem.transmit) {
                        Label(modem.isTransmitting ? "Transmitting..." : "Send Over Sound", systemImage: "speaker.wave.3.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(modem.isTransmitting)
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Decoded Output").font(.caption).foregroundStyle(.secondary)
                    Text(modem.rxText.isEmpty ? "Waiting for FSK preamble (0xAE)..." : modem.rxText)
                        .font(.system(.body, design: .monospaced))
                        .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
                        .padding(12)
                        .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                    Button(action: modem.toggleListen) {
                        Label(modem.isListening ? "Stop Listening" : "Listen & Decode", systemImage: modem.isListening ? "stop.fill" : "ear.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(modem.isListening ? .red : .cyan)
                }

                Text(modem.status).font(.caption2).foregroundStyle(.secondary)
                Spacer()
            }
            .padding()
            .navigationTitle("Acoustic FSK Modem")
        }
    }
}
