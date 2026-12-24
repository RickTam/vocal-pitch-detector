import Foundation

enum KeyboardSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var title: String {
        switch self {
        case .small: "小"
        case .medium: "中"
        case .large: "大"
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

    static func scaledWidth(base: Double, semitonesVisible: Double) -> Double {
        let span = min(48, max(8, semitonesVisible))
        let scale = referenceSemitones / span
        return min(88, max(28, base * scale))
    }
}

enum PracticePattern: String, CaseIterable, Identifiable {
    case turn = "12321"
    case scale = "123454321"
    case arpeggio = "13531"
    var id: String { rawValue }
    var title: String { rawValue }
    var degrees: [Int] {
        switch self {
        case .turn: [0, 2, 4, 2, 0]
        case .scale: [0, 2, 4, 5, 7, 5, 4, 2, 0]
        case .arpeggio: [0, 4, 7, 4, 0]
        }
    }
}

enum PracticeDirection: String, CaseIterable, Identifiable {
    case up, down, both
    var id: String { rawValue }
    var title: String {
        switch self {
        case .up: "上行"
        case .down: "下行"
        case .both: "上下行"
        }
    }
}

enum SequenceShift: String, CaseIterable, Identifiable {
    case none, up, down
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "不模进"
        case .up: "半音上行"
        case .down: "半音下行"
        }
    }
}

struct GuideNote: Identifiable, Codable, Equatable {
    var id = UUID()
    var start: Double
    var duration: Double
    var midi: Int
}

struct PracticeSong: Codable {
    var title: String
    var notes: [PracticeSongNote]
}

struct PracticeSongNote: Codable {
    var midi: Int
    var beats: Double
}

enum PracticeGuide {
    static func notes(
        startMidi: Int,
        pattern: PracticePattern,
        direction: PracticeDirection,
        shift: SequenceShift,
        repeats: Int,
        bpm: Double
    ) -> [GuideNote] {
        let beat = 60.0 / max(40, bpm)
        var cursor = 0.35
        var notes: [GuideNote] = []
        let steps = max(1, repeats)
        for step in 0..<steps {
            let offset: Int
            switch shift {
            case .none: offset = 0
            case .up: offset = step
            case .down: offset = -step
            }
            let root = min(84, max(36, startMidi + offset))
            for midi in sequence(root: root, pattern: pattern, direction: direction) {
                notes.append(GuideNote(start: cursor, duration: beat * 0.86, midi: midi))
                cursor += beat
            }
            cursor += beat * 0.5
        }
        return notes
    }

    static func notes(from song: PracticeSong, bpm: Double) -> [GuideNote] {
        let beat = 60.0 / max(40, bpm)
        var cursor = 0.35
        return song.notes.map { item in
            let duration = max(0.2, item.beats) * beat
            let note = GuideNote(start: cursor, duration: duration * 0.9, midi: min(96, max(24, item.midi)))
            cursor += duration
            return note
        }
    }

    static func song(from notes: [GuideNote], bpm: Double, title: String) -> PracticeSong {
        let beat = 60.0 / max(40, bpm)
        return PracticeSong(
            title: title,
            notes: notes.map { PracticeSongNote(midi: $0.midi, beats: max(0.25, ($0.duration / beat * 4).rounded() / 4)) }
        )
    }

    private static func sequence(root: Int, pattern: PracticePattern, direction: PracticeDirection) -> [Int] {
        let up = pattern.degrees.map { root + $0 }
        switch direction {
        case .up: return up
        case .down: return up.reversed()
        case .both: return up + up.dropLast().reversed()
        }
    }
}
