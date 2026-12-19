import SwiftUI

@main
struct RiscVBenchApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @StateObject private var vm = RV32IM()
    @State private var selectedPreset = samplePrograms[0].id
    @State private var sourceCode = samplePrograms[0].code
    @State private var lineMap: [UInt32: String] = [:]
    @State private var errorMsg: String? = nil
    @State private var isRunning = false
    @State private var tab = 0
    @State private var tick = 0

    private let timer = Timer.publish(every: 0.03, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                Picker("View", selection: $tab) {
                    Text("Display & Console").tag(0)
                    Text("Assembly").tag(1)
                    Text("Registers").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)

                if let err = errorMsg {
                    Text(err).font(.caption).foregroundStyle(.red).padding(.horizontal)
                }

                if tab == 0 {
                    VStack(spacing: 12) {
                        FramebufferView(pixels: vm.framebuffer, tick: tick)
                            .frame(width: 256, height: 256)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.3)))

                        HStack {
                            Text(String(format: "PC 0x%04X", vm.pc))
                            Spacer()
                            Text("Cycles: \(vm.cycles)")
                            Spacer()
                            Text(vm.halted ? (vm.lastTrap ?? "HALTED") : (isRunning ? "RUNNING" : "PAUSED"))
                                .foregroundStyle(vm.halted ? .orange : .green)
                        }
                        .font(.caption.monospaced())
                        .padding(.horizontal)

                        ScrollView {
                            Text(vm.consoleOutput.isEmpty ? "(UART console empty)" : vm.consoleOutput)
                                .font(.system(.caption, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                        }
                        .background(.secondary.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .padding(.horizontal)
                    }
                } else if tab == 1 {
                    VStack(spacing: 8) {
                        Picker("Preset", selection: $selectedPreset) {
                            ForEach(samplePrograms) { p in Text(p.name).tag(p.id) }
                        }
                        .pickerStyle(.menu)
                        .onChange(of: selectedPreset) { _, newId in
                            if let p = samplePrograms.first(where: { $0.id == newId }) {
                                sourceCode = p.code
                                assembleAndLoad()
                            }
                        }

                        TextEditor(text: $sourceCode)
                            .font(.system(.caption, design: .monospaced))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .padding(6)
                            .background(.secondary.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .padding(.horizontal)
                    }
                } else {
                    List(0..<32, id: \.self) { i in
                        HStack {
                            Text(String(format: "x%-2d (%@)", i, RV32IM.abiNames[i]))
                                .font(.system(.caption, design: .monospaced))
                            Spacer()
                            Text(String(format: "0x%08X  (%d)", vm.regs[i], Int32(bitPattern: vm.regs[i])))
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(vm.regs[i] != vm.prevRegs[i] ? .blue : .primary)
                        }
                    }
                    .listStyle(.plain)
                }

                HStack(spacing: 10) {
                    Button("Assemble") { assembleAndLoad() }.buttonStyle(.bordered)
                    Button("Step") {
                        isRunning = false
                        vm.step()
                        tick &+= 1
                    }.buttonStyle(.bordered)
                    Button(isRunning ? "Pause" : "Run") {
                        if vm.halted { assembleAndLoad() }
                        isRunning.toggle()
                    }.buttonStyle(.borderedProminent)
                }
                .padding(.bottom, 8)
            }
            .navigationTitle("RiscVBench (RV32IM)")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { assembleAndLoad() }
            .onReceive(timer) { _ in
                guard isRunning else { return }
                vm.run(steps: 6_000)
                if vm.halted { isRunning = false }
                tick &+= 1
            }
        }
    }

    private func assembleAndLoad() {
        isRunning = false
        do {
            let res = try RV32Assembler.assemble(sourceCode)
            lineMap = res.lineMap
            vm.load(words: res.words)
            errorMsg = nil
            tick &+= 1
        } catch {
            errorMsg = error.localizedDescription
        }
    }
}

struct FramebufferView: View {
    let pixels: [UInt32]
    let tick: Int

    var body: some View {
        Canvas { ctx, size in
            let pw = size.width / CGFloat(RV32IM.fbWidth)
            let ph = size.height / CGFloat(RV32IM.fbHeight)
            for y in 0..<RV32IM.fbHeight {
                for x in 0..<RV32IM.fbWidth {
                    let argb = pixels[y * RV32IM.fbWidth + x]
                    let r = Double((argb >> 16) & 0xFF) / 255.0
                    let g = Double((argb >> 8) & 0xFF) / 255.0
                    let b = Double(argb & 0xFF) / 255.0
                    ctx.fill(
                        Path(CGRect(x: CGFloat(x) * pw, y: CGFloat(y) * ph, width: pw + 0.5, height: ph + 0.5)),
                        with: .color(Color(red: r, green: g, blue: b))
                    )
                }
            }
        }
    }
}
