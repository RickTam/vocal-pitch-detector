import Foundation

enum AppName {
    static let display = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? AppName.english
    static let english = "Vocal Pitch Detector"
}

struct PitchSample: Identifiable, Codable, Equatable {
    var id = UUID()
    var time: Double
    var midi: Double?
}

struct SavedTake: Identifiable, Codable {
    var id = UUID()
    var title: String
    var createdAt: Date
    var samples: [PitchSample]
    var audioFileName: String
}

enum PitchMath {
    static let noteNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    static func midi(fromHz hz: Float) -> Double {
        69.0 + 12.0 * log2(Double(hz) / 440.0)
    }

    static func noteName(midi: Double) -> String {
        let nearest = Int(midi.rounded())
        let index = ((nearest % 12) + 12) % 12
        let octave = nearest / 12 - 1
        return "\(noteNames[index])\(octave)"
    }

    static func isBlackKey(midi: Int) -> Bool {
        [1, 3, 6, 8, 10].contains(((midi % 12) + 12) % 12)
    }

    static func cents(midi: Double) -> Double {
        (midi - midi.rounded()) * 100.0
    }
}

enum KeyboardSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var title: String {
        switch self {
        case .small: String(localized: "小")
        case .medium: String(localized: "中")
        case .large: String(localized: "大")
        }
    }
    var width: Double {
        switch self {
        case .small: 36
        case .medium: 46
        case .large: 60
        }
    }

    static let referenceSemitones = 24.0

    static func deviceScale(screenWidth: Double) -> Double {
        min(1.9, max(0.92, pow(screenWidth / 402.0, 0.62)))
    }

    static func scaledWidth(base: Double, semitonesVisible: Double, screenWidth: Double) -> Double {
        let span = min(48, max(8, semitonesVisible))
        let zoom = referenceSemitones / span
        let device = deviceScale(screenWidth: screenWidth)
        return min(88 * device, max(28, base * zoom * device))
    }
}
