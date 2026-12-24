import AVFoundation
import Foundation

@MainActor
final class Metronome {
    private var timer: Timer?
    private var beat = 0
    private var player: AVAudioPlayer?
    var onBeat: ((Int, Bool) -> Void)?

    func start(bpm: Double, beatsPerBar: Int) {
        stop()
        beat = 0
        let interval = 60.0 / max(40, bpm)
        tick(beatsPerBar: beatsPerBar)
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick(beatsPerBar: beatsPerBar)
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player?.stop()
        player = nil
    }

    private func tick(beatsPerBar: Int) {
        let accent = beat % max(1, beatsPerBar) == 0
        playClick(accent: accent)
        onBeat?(beat, accent)
        beat += 1
    }

    private func playClick(accent: Bool) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(accent ? "beat-accent.wav" : "beat-click.wav")
        if !FileManager.default.fileExists(atPath: url.path) {
            try? SessionStore.writeWav(samples: clickSamples(accent: accent), sampleRate: 22_050, to: url)
        }
        player = try? AVAudioPlayer(contentsOf: url)
        player?.volume = accent ? 0.9 : 0.55
        player?.play()
    }

    private func clickSamples(accent: Bool) -> [Float] {
        let rate = 22_050.0
        let count = Int(rate * 0.045)
        let hz = accent ? 1_320.0 : 880.0
        return (0..<count).map { index in
            let t = Double(index) / rate
            let envelope = Float(exp(-t * 48))
            return envelope * Float(sin(2 * Double.pi * hz * t)) * 0.7
        }
    }
}
