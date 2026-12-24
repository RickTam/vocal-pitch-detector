import AVFoundation
import Foundation

@MainActor
final class KeyTonePlayer {
    private var player: AVAudioPlayer?
    private var cache: [Int: URL] = [:]

    func play(midi: Int) {
        let clamped = min(96, max(24, midi))
        let url = toneURL(midi: clamped)
        player?.stop()
        player = try? AVAudioPlayer(contentsOf: url)
        player?.volume = 0.72
        player?.play()
    }

    func stop() {
        player?.stop()
        player = nil
    }

    private func toneURL(midi: Int) -> URL {
        if let cached = cache[midi] { return cached }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("key-\(midi).wav")
        if !FileManager.default.fileExists(atPath: url.path) {
            try? SessionStore.writeWav(samples: toneSamples(midi: midi), sampleRate: 22_050, to: url)
        }
        cache[midi] = url
        return url
    }

    private func toneSamples(midi: Int) -> [Float] {
        let rate = 22_050.0
        let count = Int(rate * 0.42)
        let hz = 440.0 * pow(2.0, (Double(midi) - 69.0) / 12.0)
        return (0..<count).map { index in
            let t = Double(index) / rate
            let attack = min(1, t * 80)
            let decay = exp(-t * 5.2)
            let fundamental = sin(2 * Double.pi * hz * t)
            let overtone = 0.22 * sin(4 * Double.pi * hz * t)
            return Float(0.55 * attack * decay * (fundamental + overtone))
        }
    }
}
