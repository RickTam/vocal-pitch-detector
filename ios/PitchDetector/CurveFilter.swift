import Foundation

enum CurveFilter {
    static func apply(_ samples: [PitchSample]) -> [PitchSample] {
        guard samples.count > 2 else { return samples }
        var midi = samples.map(\.midi)
        midi = median(midi)
        midi = flattenShortExcursions(midi)
        midi = dropShortIslands(midi, minimum: 3)
        return zip(samples, midi).map { PitchSample(id: $0.id, time: $0.time, midi: $1) }
    }

    private static func flattenShortExcursions(_ midi: [Double?]) -> [Double?] {
        var result = midi
        var index = 1
        while index < result.count - 1 {
            guard let previous = result[index - 1], let current = result[index], abs(current - previous) > 1.6 else {
                index += 1
                continue
            }
            var end = index
            while end < result.count, let value = result[end], abs(value - previous) > 1.6, end - index < 3 {
                end += 1
            }
            if end - index <= 3, end < result.count, let next = result[end], abs(next - previous) < 1.2 {
                for cursor in index..<end { result[cursor] = (previous + next) / 2 }
                index = end
            } else {
                index += 1
            }
        }
        return result
    }

    private static func median(_ midi: [Double?]) -> [Double?] {
        midi.indices.map { index in
            guard midi[index] != nil else { return nil }
            let window = midi[max(0, index - 2)...min(midi.count - 1, index + 2)].compactMap { $0 }.sorted()
            guard window.count >= 3 else { return midi[index] }
            return window[window.count / 2]
        }
    }

    private static func dropShortIslands(_ midi: [Double?], minimum: Int) -> [Double?] {
        var result = midi
        var index = 0
        while index < result.count {
            guard result[index] != nil else {
                index += 1
                continue
            }
            var end = index
            while end < result.count, result[end] != nil { end += 1 }
            if end - index < minimum {
                for cursor in index..<end { result[cursor] = nil }
            }
            index = end
        }
        return result
    }
}
