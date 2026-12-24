import Foundation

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
