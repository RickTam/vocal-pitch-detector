import AudioToolbox
import AVFoundation
import Foundation

@MainActor
final class KeyTonePlayer {
    private let engine = AVAudioEngine()
    private let sampler = AVAudioUnitSampler()
    private var activeNote: UInt8?
    private var ready = false
    private var fallback: AVAudioPlayer?
    private var reference = 440

    init() {
        engine.attach(sampler)
        engine.connect(sampler, to: engine.mainMixerNode, format: nil)
        engine.mainMixerNode.outputVolume = 0.8
    }

    func play(midi: Int, reference: Int) {
        self.reference = reference
        let note = UInt8(min(96, max(24, midi)))
        if prepareSampler() {
            if let activeNote, activeNote != note {
                sampler.stopNote(activeNote, onChannel: 0)
            }
            sampler.globalTuning = 1200 * log2(Float(reference) / 440)
            sampler.startNote(note, withVelocity: 92, onChannel: 0)
            activeNote = note
            return
        }
        playFallback(midi: Int(note))
    }

    func stop() {
        if let activeNote {
            sampler.stopNote(activeNote, onChannel: 0)
        }
        activeNote = nil
        fallback?.stop()
        fallback = nil
    }

    private func prepareSampler() -> Bool {
        if !ready {
            guard let url = soundBankURL() else { return false }
            do {
                // Piano 2 in Apple's GS bank: bright acoustic, the upright voice.
                try sampler.loadSoundBankInstrument(
                    at: url,
                    program: 1,
                    bankMSB: UInt8(kAUSampler_DefaultMelodicBankMSB),
                    bankLSB: UInt8(kAUSampler_DefaultBankLSB)
                )
                ready = true
            } catch {
                return false
            }
        }
        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                return false
            }
        }
        return true
    }

    private func soundBankURL() -> URL? {
        if let bundled = Bundle.main.url(forResource: "gs_instruments", withExtension: "dls") {
            return bundled
        }
        let system = URL(fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/Resources/gs_instruments.dls")
        if FileManager.default.fileExists(atPath: system.path) {
            return system
        }
        return nil
    }

    private func playFallback(midi: Int) {
        let url = fallbackURL(midi: midi)
        fallback?.stop()
        fallback = try? AVAudioPlayer(contentsOf: url)
        fallback?.volume = 0.72
        fallback?.play()
    }

    private func fallbackURL(midi: Int) -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("key-\(reference)-\(midi).wav")
        if !FileManager.default.fileExists(atPath: url.path) {
            try? SessionStore.writeWav(samples: fallbackSamples(midi: midi), sampleRate: 22_050, to: url)
        }
        return url
    }

    private func fallbackSamples(midi: Int) -> [Float] {
        let rate = 22_050.0
        let count = Int(rate * 0.42)
        let hz = Double(reference) * pow(2.0, (Double(midi) - 69.0) / 12.0)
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
