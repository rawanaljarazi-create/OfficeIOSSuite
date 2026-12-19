import Foundation

enum ChannelKind: Int, CaseIterable, Identifiable {
    case pulse = 0
    case bass = 1
    case fmBell = 2
    case drums = 3

    var id: Int { rawValue }

    var name: String {
        switch self {
        case .pulse: return "PULSE"
        case .bass: return "BASS"
        case .fmBell: return "FM ARP"
        case .drums: return "DRUMS"
        }
    }

    var defaultMidi: Int {
        switch self {
        case .pulse: return 69
        case .bass: return 45
        case .fmBell: return 76
        case .drums: return 36
        }
    }
}

struct StepCell: Equatable {
    var active: Bool = false
    var midi: Int = 60 // For drums: 36=Kick, 38=Snare, 42=Hat, 46=OpenHat
}

struct DemoSong: Identifiable {
    let id: String
    let name: String
    let bpm: Double
    let duty: Float
    let tracks: [[StepCell]]
}

enum NoteHelper {
    static let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    static func label(midi: Int, channel: ChannelKind) -> String {
        if channel == .drums {
            switch midi {
            case 36: return "KCK"
            case 38: return "SNR"
            case 42: return "HAT"
            default: return "OHH"
            }
        }
        let n = names[((midi % 12) + 12) % 12]
        let oct = (midi / 12) - 1
        return "\(n)\(oct)"
    }

    static func freq(midi: Int) -> Float {
        return 440.0 * powf(2.0, Float(midi - 69) / 12.0)
    }

    static func nextDrum(_ midi: Int) -> Int {
        switch midi {
        case 36: return 38
        case 38: return 42
        case 42: return 46
        default: return 36
        }
    }
}

enum DemoSongs {
    private static func makeTrack(_ notes: [Int?]) -> [StepCell] {
        return notes.map { n in
            if let m = n { return StepCell(active: true, midi: m) }
            return StepCell(active: false, midi: 60)
        }
    }

    static let all: [DemoSong] = [
        DemoSong(
            id: "neon",
            name: "Neon Run",
            bpm: 136,
            duty: 0.25,
            tracks: [
                makeTrack([69, nil, 72, 76, nil, 72, 74, nil, 76, nil, 79, 76, 74, nil, 72, nil]),
                makeTrack([45, nil, 45, nil, 48, nil, 48, nil, 43, nil, 43, nil, 41, nil, 43, nil]),
                makeTrack([81, 84, nil, 88, 84, nil, 81, 84, 79, 83, nil, 86, 83, nil, 79, nil]),
                makeTrack([36, 42, 42, 42, 38, 42, 36, 42, 36, 42, 46, 42, 38, 42, 36, 42]),
            ]
        ),
        DemoSong(
            id: "boss",
            name: "Dungeon Boss",
            bpm: 152,
            duty: 0.125,
            tracks: [
                makeTrack([64, 65, 67, nil, 64, 65, 70, nil, 69, 67, 65, 64, 62, nil, 64, nil]),
                makeTrack([40, 40, nil, 40, 41, 41, nil, 41, 43, 43, nil, 43, 38, nil, 40, nil]),
                makeTrack([76, nil, 79, nil, 77, nil, 81, nil, 79, nil, 83, nil, 76, 79, 83, nil]),
                makeTrack([36, 42, 36, 42, 38, 42, 36, 46, 36, 36, 42, 36, 38, 42, 38, 46]),
            ]
        ),
        DemoSong(
            id: "starlight",
            name: "Starlight",
            bpm: 112,
            duty: 0.5,
            tracks: [
                makeTrack([72, nil, nil, 76, 79, nil, 76, nil, 74, nil, nil, 71, 72, nil, nil, nil]),
                makeTrack([48, nil, 55, nil, 45, nil, 52, nil, 41, nil, 48, nil, 43, nil, 50, nil]),
                makeTrack([84, 79, 88, 79, 81, 76, 84, 76, 77, 72, 81, 72, 79, 74, 83, 74]),
                makeTrack([36, nil, 42, nil, 38, nil, 42, 46, 36, nil, 42, nil, 38, nil, 42, nil]),
            ]
        ),
    ]
}
