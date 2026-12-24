import AVFoundation
import Combine
import Foundation

struct PitchDisplay: Equatable {
    var voiced = false
    var noteName = "—"
    var frequencyHz: Float = 0
    var cents: Float = 0
    var clarity: Float = 0
}

@MainActor
final class PitchEngine: ObservableObject {
    @Published var display = PitchDisplay()
    @Published var isListening = false
    @Published var permissionDenied = false
    @Published var statusText = "点按开始，对准麦克风发声"

    private let audioEngine = AVAudioEngine()
    private var detector: OpaquePointer?
    private var demoTimer: Timer?
    private var demoPhase: Float = 0
    private let demoHz: Float = 440

    deinit {
        if let detector {
            pitch_detector_destroy(detector)
        }
    }

    func toggleListening() {
        if isListening {
            stop()
        } else {
            startMicrophone()
        }
    }

    func playDemoTone() {
        stop()
        ensureDetector(sampleRate: 48_000)
        isListening = true
        statusText = "正在播放 A4 试音"
        demoTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pushDemoBlock()
            }
        }
    }

    func stop() {
        demoTimer?.invalidate()
        demoTimer = nil
        if audioEngine.isRunning {
            audioEngine.inputNode.removeTap(onBus: 0)
            audioEngine.stop()
        }
        isListening = false
        display = PitchDisplay()
        statusText = "已停止"
        if let detector {
            pitch_detector_reset(detector)
        }
    }

    private func startMicrophone() {
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                guard granted else {
                    self.permissionDenied = true
                    self.statusText = "需要麦克风权限才能检测音高"
                    return
                }
                self.permissionDenied = false
                self.beginCapture()
            }
        }
    }

    private func beginCapture() {
        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [])
            try session.setPreferredSampleRate(48_000)
            try session.setActive(true)

            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            let sampleRate = Float(format.sampleRate == 0 ? 48_000 : format.sampleRate)
            ensureDetector(sampleRate: sampleRate)

            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                guard let channel = buffer.floatChannelData?[0] else { return }
                let count = Int(buffer.frameLength)
                let samples = Array(UnsafeBufferPointer(start: channel, count: count))
                Task { @MainActor in
                    self?.consume(samples)
                }
            }

            try audioEngine.start()
            isListening = true
            statusText = "正在听音"
        } catch {
            statusText = "无法启动麦克风"
            isListening = false
        }
    }

    private func ensureDetector(sampleRate: Float) {
        if detector == nil {
            detector = pitch_detector_create(sampleRate)
        } else {
            pitch_detector_reset(detector)
        }
    }

    private func pushDemoBlock() {
        let sampleRate: Float = 48_000
        let count = 1024
        var samples = [Float](repeating: 0, count: count)
        for i in 0..<count {
            samples[i] = 0.4 * sin(demoPhase)
            demoPhase += 2 * Float.pi * demoHz / sampleRate
            if demoPhase > 2 * Float.pi {
                demoPhase -= 2 * Float.pi
            }
        }
        consume(samples)
    }

    private func consume(_ samples: [Float]) {
        guard let detector else { return }
        let reading = samples.withUnsafeBufferPointer { buffer in
            pitch_detector_process(detector, buffer.baseAddress, Int32(buffer.count))
        }
        if reading.voiced != 0 {
            display = PitchDisplay(
                voiced: true,
                noteName: withUnsafeBytes(of: reading.note_name) { raw in
                    String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
                },
                frequencyHz: reading.frequency_hz,
                cents: reading.cents,
                clarity: reading.clarity
            )
            statusText = "已检测到音高"
        } else if isListening {
            display.voiced = false
            display.clarity = reading.clarity
        }
    }
}
