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
    @Published var curveFilterEnabled = UserDefaults.standard.bool(forKey: "curveFilterEnabled")
    @Published var beatGridEnabled = UserDefaults.standard.bool(forKey: "beatGridEnabled")
    @Published var metronomeBPM = UserDefaults.standard.object(forKey: "metronomeBPM") as? Double ?? 80
    @Published var beatsPerBar = UserDefaults.standard.object(forKey: "beatsPerBar") as? Int ?? 4
    @Published var metronomeRunning = false
    @Published var beatFlash = false
    @Published var keyboardSize = KeyboardSize(rawValue: UserDefaults.standard.string(forKey: "keyboardSize") ?? "") ?? .small
    @Published var lockVertical = UserDefaults.standard.bool(forKey: "lockVertical")
    @Published var guideNotes: [GuideNote] = []
    @Published var practiceStartMidi = 60
    @Published var practicePattern = PracticePattern.scale
    @Published var practiceDirection = PracticeDirection.both
    @Published var sequenceShift = SequenceShift.up
    @Published var practiceRepeats = 3
    @Published var filteredSamples: [PitchSample] = []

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
    private let metronome = Metronome()
    private let keyTone = KeyTonePlayer()
    private var guidePlayer: AVAudioPlayer?
    private var pendingGuide: [GuideNote] = []
    private var pressedKey: Int?

    var isSessionActive: Bool { isRecording || isPaused }
    var chartSamples: [PitchSample] { curveFilterEnabled ? filteredSamples : samples }
    var audioFileURL: URL? { audioURL }
    var canExportMidi: Bool { chartSamples.contains { $0.midi != nil } }

    func exportMidi() -> URL? {
        guard let data = MidiExport.data(samples: chartSamples, bpm: metronomeBPM, beatsPerBar: beatsPerBar) else {
            statusText = "还没有可导出的音高"
            return nil
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("音调仪-旋律.mid")
        do {
            try data.write(to: url, options: .atomic)
            statusText = "已按 \(Int(metronomeBPM)) BPM 生成 MIDI"
            return url
        } catch {
            statusText = "MIDI 导出失败"
            return nil
        }
    }

    init() {
        savedTakes = SessionStore.load()
        metronome.onBeat = { [weak self] _, accent in
            self?.beatFlash = accent
        }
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

    func newTake(clearGuide: Bool = true) {
        stopPlayback()
        stopCapture()
        samples = []
        filteredSamples = []
        if !pendingGuide.isEmpty {
            guideNotes = pendingGuide
            pendingGuide = []
        } else if clearGuide {
            guideNotes = []
        }
        guidePlayer?.stop()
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
        newTake(clearGuide: true)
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
        refreshFilter()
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
                    self.pendingGuide = []
                    self.statusText = "需要麦克风权限才能检测音高"
                    return
                }
                self.beginCapture()
            }
        }
    }

    private func beginCapture() {
        newTake(clearGuide: false)
        if !guideNotes.isEmpty { fitGuideRange() }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(metronomeRunning ? .playAndRecord : .record, mode: .measurement, options: [.defaultToSpeaker])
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
            refreshFilter()
            publishCurrentPitch()
            updateRange()
            followPitchIfNeeded()
        } else {
            samples.append(PitchSample(time: time, midi: nil))
            refreshFilter()
            currentNote = "—"
            currentHz = 0
        }
    }

    func setCurveFilter(_ enabled: Bool) {
        curveFilterEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "curveFilterEnabled")
        refreshFilter()
        publishCurrentPitch()
        updateRange()
    }

    func setBeatGrid(_ enabled: Bool) {
        beatGridEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "beatGridEnabled")
    }

    func setMetronomeBPM(_ bpm: Double) {
        metronomeBPM = min(208, max(40, bpm))
        UserDefaults.standard.set(metronomeBPM, forKey: "metronomeBPM")
        if metronomeRunning { startMetronome() }
    }

    func setBeatsPerBar(_ beats: Int) {
        beatsPerBar = beats
        UserDefaults.standard.set(beats, forKey: "beatsPerBar")
        if metronomeRunning { startMetronome() }
    }

    func toggleMetronome() {
        if metronomeRunning {
            metronome.stop()
            metronomeRunning = false
            beatFlash = false
        } else {
            startMetronome()
        }
    }

    func setKeyboardSize(_ size: KeyboardSize) {
        keyboardSize = size
        UserDefaults.standard.set(size.rawValue, forKey: "keyboardSize")
    }

    func setLockVertical(_ locked: Bool) {
        lockVertical = locked
        UserDefaults.standard.set(locked, forKey: "lockVertical")
    }

    func playKey(_ midi: Int) {
        guard pressedKey != midi else { return }
        pressedKey = midi
        prepareKeyAudio()
        keyTone.play(midi: midi)
    }

    func releaseKey() {
        pressedKey = nil
        keyTone.stop()
    }

    private func prepareKeyAudio() {
        let session = AVAudioSession.sharedInstance()
        if isRecording || isPaused || metronomeRunning {
            try? session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .mixWithOthers])
        } else {
            try? session.setCategory(.playback, options: [.mixWithOthers])
        }
        try? session.setActive(true)
    }

    func rebuildPracticeGuide() {
        guideNotes = PracticeGuide.notes(
            startMidi: practiceStartMidi,
            pattern: practicePattern,
            direction: practiceDirection,
            shift: sequenceShift,
            repeats: practiceRepeats,
            bpm: metronomeBPM
        )
        fitGuideRange()
    }

    func playPracticeGuide() {
        rebuildPracticeGuide()
        playGuideTones()
        statusText = "正在播放练声参考"
    }

    func startPracticeSinging() {
        let notes = PracticeGuide.notes(
            startMidi: practiceStartMidi,
            pattern: practicePattern,
            direction: practiceDirection,
            shift: sequenceShift,
            repeats: practiceRepeats,
            bpm: metronomeBPM
        )
        pendingGuide = notes
        startMicrophone()
    }

    func importAudio(from url: URL) {
        stopPlayback()
        stopCapture()
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let decoded = try Self.decodeAudio(url)
            newTake()
            sampleRate = Double(decoded.sampleRate)
            ensureDetector(sampleRate: Float(decoded.sampleRate))
            var cursor = 0
            let block = 960
            while cursor < decoded.samples.count {
                let end = min(decoded.samples.count, cursor + block)
                consume(Array(decoded.samples[cursor..<end]))
                cursor = end
            }
            let destination = SessionStore.directory.appendingPathComponent("\(UUID().uuidString).\(url.pathExtension.isEmpty ? "wav" : url.pathExtension)")
            if url.pathExtension.lowercased() == "wav" {
                try SessionStore.writeWav(samples: decoded.samples, sampleRate: decoded.sampleRate, to: destination)
            } else {
                try FileManager.default.copyItem(at: url, to: destination)
            }
            audioURL = destination
            playhead = 0
            followLive = false
            updateRange()
            fitVisibleRange()
            statusText = "已从音频文件识别音高"
        } catch {
            statusText = "无法识别这个音频文件"
        }
    }

    func importPracticeSong(from url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let song = try JSONDecoder().decode(PracticeSong.self, from: data)
            guideNotes = PracticeGuide.notes(from: song, bpm: metronomeBPM)
            fitGuideRange()
            statusText = "已导入练声曲 \(song.title)"
        } catch {
            statusText = "练声曲文件无法读取"
        }
    }

    func exportPracticeSong() -> URL? {
        if guideNotes.isEmpty { rebuildPracticeGuide() }
        let song = PracticeGuide.song(from: guideNotes, bpm: metronomeBPM, title: "练声曲")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("practice-song.json")
        guard let data = try? JSONEncoder().encode(song) else { return nil }
        try? data.write(to: url, options: .atomic)
        return url
    }

    private func startMetronome() {
        try? AVAudioSession.sharedInstance().setCategory(isRecording ? .playAndRecord : .playback, options: [.defaultToSpeaker, .mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        metronome.start(bpm: metronomeBPM, beatsPerBar: beatsPerBar)
        metronomeRunning = true
        statusText = "节拍器 \(Int(metronomeBPM)) BPM"
    }

    private func refreshFilter() {
        filteredSamples = CurveFilter.apply(samples)
    }

    private func publishCurrentPitch() {
        guard let midi = chartSamples.last(where: { $0.midi != nil })?.midi else {
            currentNote = "—"
            currentHz = 0
            return
        }
        currentNote = PitchMath.noteName(midi: midi)
        currentHz = Float(440.0 * pow(2.0, (midi - 69.0) / 12.0))
        currentCents = PitchMath.cents(midi: midi)
    }

    private func followPitchIfNeeded() {
        guard followLive, isSessionActive, let midi = chartSamples.last?.midi else { return }
        let margin = semitonesVisible * 0.28
        let top = midiCenter + semitonesVisible / 2
        let bottom = midiCenter - semitonesVisible / 2
        if midi > top - margin || midi < bottom + margin {
            midiCenter = min(96, max(36, midi))
        }
    }

    private func fitGuideRange() {
        let pitches = guideNotes.map { Double($0.midi) }
        guard let low = pitches.min(), let high = pitches.max() else { return }
        midiCenter = (low + high) / 2
        semitonesVisible = min(36, max(16, high - low + 8))
        followLive = false
    }

    private func playGuideTones() {
        let rate = 22_050
        let end = (guideNotes.last.map { $0.start + $0.duration } ?? 0) + 0.2
        let count = max(1, Int(end * Double(rate)))
        var pcm = [Float](repeating: 0, count: count)
        for note in guideNotes {
            let hz = 440.0 * pow(2.0, (Double(note.midi) - 69.0) / 12.0)
            let start = Int(note.start * Double(rate))
            let length = Int(note.duration * Double(rate))
            for index in 0..<length {
                let sampleIndex = start + index
                guard pcm.indices.contains(sampleIndex) else { continue }
                let t = Double(index) / Double(rate)
                let envelope = min(1, t * 30) * min(1, (note.duration - t) * 18)
                pcm[sampleIndex] = Float(0.28 * envelope * sin(2 * Double.pi * hz * t))
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("practice-guide.wav")
        try? SessionStore.writeWav(samples: pcm, sampleRate: rate, to: url)
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        guidePlayer = try? AVAudioPlayer(contentsOf: url)
        guidePlayer?.play()
    }

    private static func decodeAudio(_ url: URL) throws -> (samples: [Float], sampleRate: Int) {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            throw NSError(domain: "pitch", code: 1)
        }
        try file.read(into: buffer)
        let frames = Int(buffer.frameLength)
        let channels = Int(format.channelCount)
        guard let data = buffer.floatChannelData else { throw NSError(domain: "pitch", code: 2) }
        var samples = [Float](repeating: 0, count: frames)
        for frame in 0..<frames {
            var sum: Float = 0
            for channel in 0..<channels {
                sum += data[channel][frame]
            }
            samples[frame] = sum / Float(max(1, channels))
        }
        return (samples, Int(format.sampleRate))
    }

    private func fitVisibleRange() {
        let voiced = chartSamples.compactMap(\.midi)
        guard let low = voiced.min(), let high = voiced.max() else { return }
        midiCenter = (low + high) / 2
        semitonesVisible = min(36, max(16, high - low + 8))
    }

    private func updateRange() {
        let voiced = chartSamples.compactMap(\.midi)
        guard let low = voiced.min(), let high = voiced.max() else {
            rangeText = "音域 —"
            return
        }
        rangeText = "音域 \(PitchMath.noteName(midi: low)) – \(PitchMath.noteName(midi: high))"
    }
}
