import AVFoundation
import Combine
import Foundation

@MainActor
final class PitchEngine: ObservableObject {
    @Published var samples: [PitchSample] = []
    @Published var currentNote = "—"
    @Published var currentHz: Float = 0
    @Published var currentCents: Double = 0
    @Published var rangeText = "音域 —"
    @Published var statusText = "点中间按钮开始录制"
    @Published var isRecording = false
    @Published var isPaused = false
    @Published var isPlaying = false
    @Published var elapsed: Double = 0
    @Published var playhead: Double?
    @Published var savedTakes: [SavedTake] = []
    @Published var followLive = true
    @Published var midiCenter = 64.0
    @Published var semitonesVisible = 24.0

    private let audioEngine = AVAudioEngine()
    private var player: AVAudioPlayer?
    private var detector: OpaquePointer?
    private var demoTimer: Timer?
    private var playTimer: Timer?
    private var pcm: [Float] = []
    private var sampleRate: Double = 48_000
    private var sampleCursor = 0
    private var demoTime: Double = 0
    private var audioURL: URL?
    private var lastVoicedMidi: Double?
    private var playbackStartedAt: Date?
    private var demoPhase: Double = 0
    private var demoActive = false
    private var tapInstalled = false

    var isSessionActive: Bool { isRecording || isPaused }

    init() {
        savedTakes = SessionStore.load()
    }

    deinit {
        if let detector {
            pitch_detector_destroy(detector)
        }
    }

    func toggleRecordPause() {
        if isRecording {
            pauseSession()
        } else if isPaused {
            resumeSession()
        } else {
            startMicrophone()
        }
    }

    func endSession() {
        guard isSessionActive else { return }
        stopRecording()
    }

    func newTake() {
        stopPlayback()
        stopCapture()
        samples = []
        pcm = []
        sampleCursor = 0
        elapsed = 0
        playhead = nil
        currentNote = "—"
        currentHz = 0
        rangeText = "音域 —"
        statusText = "点中间按钮开始录制"
        audioURL = nil
        followLive = true
        isPaused = false
        demoActive = false
        lastVoicedMidi = nil
        midiCenter = 64
        semitonesVisible = 24
    }

    func playDemoPhrase() {
        newTake()
        ensureDetector(sampleRate: 48_000)
        sampleRate = 48_000
        isRecording = true
        isPaused = false
        demoActive = true
        statusText = "正在生成示例唱段"
        demoTime = 0
        demoPhase = 0
        startDemoTimer()
    }

    func pauseSession() {
        guard isRecording else { return }
        demoTimer?.invalidate()
        demoTimer = nil
        if audioEngine.isRunning {
            audioEngine.pause()
        }
        isRecording = false
        isPaused = true
        currentNote = "—"
        currentHz = 0
        statusText = "已暂停，点中间继续，或点结束"
    }

    func resumeSession() {
        guard isPaused else { return }
        if demoActive {
            isPaused = false
            isRecording = true
            statusText = "正在生成示例唱段"
            startDemoTimer()
            return
        }
        do {
            try audioEngine.start()
            isPaused = false
            isRecording = true
            statusText = "正在录音，曲线会跟着声音走"
        } catch {
            statusText = "无法继续录音"
        }
    }

    private func startDemoTimer() {
        demoTimer?.invalidate()
        demoTimer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pushDemoBlock()
            }
        }
    }

    func togglePlayback() {
        if isPlaying {
            stopPlayback()
        } else {
            startPlayback()
        }
    }

    func saveCurrentTake() {
        guard !samples.isEmpty, let audioURL else {
            statusText = "还没有可保存的录音"
            return
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        let take = SavedTake(
            title: "练声 \(formatter.string(from: Date()))",
            createdAt: Date(),
            samples: samples,
            audioFileName: audioURL.lastPathComponent
        )
        SessionStore.save(take)
        savedTakes = SessionStore.load()
        statusText = "已保存 \(take.title)"
    }

    func open(_ take: SavedTake) {
        stopPlayback()
        stopCapture()
        samples = take.samples
        elapsed = take.samples.last?.time ?? 0
        audioURL = SessionStore.audioURL(for: take)
        playhead = 0
        followLive = false
        updateRange()
        fitVisibleRange()
        statusText = "已打开 \(take.title)"
    }

    private func startMicrophone() {
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                guard granted else {
                    self.statusText = "需要麦克风权限才能检测音高"
                    return
                }
                self.beginCapture()
            }
        }
    }

    private func beginCapture() {
        newTake()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [])
            try session.setPreferredSampleRate(48_000)
            try session.setActive(true)

            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            sampleRate = format.sampleRate == 0 ? 48_000 : format.sampleRate
            ensureDetector(sampleRate: Float(sampleRate))

            if tapInstalled {
                input.removeTap(onBus: 0)
                tapInstalled = false
            }
            input.installTap(onBus: 0, bufferSize: 512, format: format) { [weak self] buffer, _ in
                guard let channel = buffer.floatChannelData?[0] else { return }
                let count = Int(buffer.frameLength)
                let block = Array(UnsafeBufferPointer(start: channel, count: count))
                Task { @MainActor in
                    self?.consume(block)
                }
            }

            tapInstalled = true
            try audioEngine.start()
            isRecording = true
            isPaused = false
            demoActive = false
            statusText = "正在录音，曲线会跟着声音走"
        } catch {
            statusText = "无法启动麦克风"
            isRecording = false
        }
    }

    private func stopRecording() {
        stopCapture()
        finishTake()
    }

    private func stopCapture() {
        demoTimer?.invalidate()
        demoTimer = nil
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        isRecording = false
        isPaused = false
        demoActive = false
        if let detector {
            pitch_detector_reset(detector)
        }
    }

    private func finishTake() {
        guard !pcm.isEmpty else {
            statusText = "没有录到声音"
            return
        }
        let url = SessionStore.directory.appendingPathComponent("\(UUID().uuidString).wav")
        do {
            try SessionStore.writeWav(samples: pcm, sampleRate: Int(sampleRate), to: url)
            audioURL = url
            playhead = 0
            followLive = false
            updateRange()
            fitVisibleRange()
            statusText = "录音结束，可播放回看，也可左右拖动和双指缩放"
        } catch {
            statusText = "录音保存失败"
        }
    }

    private func startPlayback() {
        guard let audioURL else {
            statusText = "还没有可播放的录音"
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            player = try AVAudioPlayer(contentsOf: audioURL)
            player?.play()
            playbackStartedAt = Date()
            playhead = 0
            isPlaying = true
            statusText = "正在回放"
            playTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.tickPlayback()
                }
            }
        } catch {
            statusText = "无法播放录音"
        }
    }

    private func tickPlayback() {
        guard let player else { return }
        if player.currentTime > 0.05 {
            playhead = player.currentTime
        } else if let playbackStartedAt {
            playhead = Date().timeIntervalSince(playbackStartedAt)
        }
        if !player.isPlaying && (playhead ?? 0) > 0.2 {
            stopPlayback()
            statusText = "回放结束"
        }
    }

    private func stopPlayback() {
        playTimer?.invalidate()
        playTimer = nil
        player?.stop()
        player = nil
        playbackStartedAt = nil
        isPlaying = false
    }

    private func ensureDetector(sampleRate: Float) {
        if detector == nil {
            detector = pitch_detector_create(sampleRate)
        } else {
            pitch_detector_reset(detector)
        }
    }

    private func pushDemoBlock() {
        let count = 960
        var block = [Float](repeating: 0, count: count)
        for index in 0..<count {
            let time = demoTime + Double(index) / sampleRate
            block[index] = demoSample(at: time)
        }
        demoTime += Double(count) / sampleRate
        consume(block)
        if demoTime >= 4.2 {
            stopRecording()
        }
    }

    private func demoSample(at time: Double) -> Float {
        let notes: [(start: Double, end: Double, hz: Double, vibrato: Bool)] = [
            (0.15, 0.95, 261.63, false),
            (1.05, 1.85, 329.63, false),
            (1.95, 2.75, 392.00, false),
            (2.85, 4.05, 523.25, true),
        ]
        guard let note = notes.first(where: { time >= $0.start && time < $0.end }) else {
            return 0
        }
        var hz = note.hz
        if note.vibrato {
            let cents = 35.0 * sin(2 * Double.pi * 5.2 * time)
            hz *= pow(2.0, cents / 1200.0)
        }
        demoPhase += 2 * Double.pi * hz / sampleRate
        if demoPhase > 2 * Double.pi {
            demoPhase -= 2 * Double.pi
        }
        return Float(0.42 * sin(demoPhase))
    }

    private func consume(_ block: [Float]) {
        guard let detector else { return }
        pcm.append(contentsOf: block)
        sampleCursor += block.count
        let reading = block.withUnsafeBufferPointer { buffer in
            pitch_detector_process(detector, buffer.baseAddress, Int32(buffer.count))
        }
        let time = Double(sampleCursor) / sampleRate
        elapsed = time
        if reading.voiced != 0 {
            var midi = PitchMath.midi(fromHz: reading.frequency_hz)
            if let lastVoicedMidi {
                let delta = midi - lastVoicedMidi
                if abs(abs(delta) - 12) < 1.2 {
                    midi -= delta > 0 ? 12 : -12
                }
            }
            lastVoicedMidi = midi
            samples.append(PitchSample(time: time, midi: midi))
            currentNote = PitchMath.noteName(midi: midi)
            currentHz = Float(440.0 * pow(2.0, (midi - 69.0) / 12.0))
            currentCents = PitchMath.cents(midi: midi)
            updateRange()
        } else {
            samples.append(PitchSample(time: time, midi: nil))
            currentNote = "—"
            currentHz = 0
        }
    }

    private func fitVisibleRange() {
        let voiced = samples.compactMap(\.midi)
        guard let low = voiced.min(), let high = voiced.max() else { return }
        midiCenter = (low + high) / 2
        semitonesVisible = min(36, max(16, high - low + 8))
    }

    private func updateRange() {
        let voiced = samples.compactMap(\.midi)
        guard let low = voiced.min(), let high = voiced.max() else {
            rangeText = "音域 —"
            return
        }
        rangeText = "音域 \(PitchMath.noteName(midi: low)) – \(PitchMath.noteName(midi: high))"
    }
}
