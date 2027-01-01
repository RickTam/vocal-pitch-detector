import AVFoundation
import Combine
import Foundation

@MainActor
final class PitchEngine: ObservableObject {
    @Published var samples: [PitchSample] = []
    @Published var currentNote = "—"
    @Published var currentHz: Float = 0
    @Published var currentCents: Double = 0
    @Published var rangeText = String(localized: "音域") + " —"
    @Published var statusText = String(localized: "点中间按钮开始录制")
    @Published var isRecording = false
    @Published var isPaused = false
    @Published var isPlaying = false
    @Published var elapsed: Double = 0
    @Published var playhead: Double?
    @Published var savedTakes: [SavedTake] = [] {
        didSet { updateFreeHistory() }
    }
    @Published private(set) var freeTakes: [SavedTake] = []

    // A deletion must not bring an older, previously archived take back into the free list.
    private func updateFreeHistory() {
        let key = "archivedTakeIDs"
        var hidden = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        hidden.formUnion(savedTakes.dropFirst(3).map { $0.id.uuidString })
        UserDefaults.standard.set(Array(hidden), forKey: key)
        freeTakes = savedTakes.prefix(3).filter { !hidden.contains($0.id.uuidString) }
    }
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
    @Published var filteredSamples: [PitchSample] = []

    private let audioEngine = AVAudioEngine()
    private var player: AVAudioPlayer?
    private var detector: OpaquePointer?
    private var playTimer: Timer?
    private var pcm: [Float] = []
    private var sampleRate: Double = 48_000
    private var sampleCursor = 0
    private var audioURL: URL?
    @Published private(set) var reference: Int = {
        let saved = UserDefaults.standard.integer(forKey: "referenceHz")
        return (420...460).contains(saved) ? saved : 440
    }()

    // Persist pitches relative to A440 so old files and recalibration preserve Hz.
    private var offset: Double { 12 * log2(440 / Double(reference)) }
    private func shifted(_ source: [PitchSample], by delta: Double) -> [PitchSample] {
        guard delta != 0 else { return source }
        return source.map { sample in
            var result = sample
            result.midi = sample.midi.map { $0 + delta }
            return result
        }
    }

    func tune(_ hz: Int) {
        guard !isSessionActive, hz != reference, (420...460).contains(hz) else { return }
        let old = offset
        reference = hz
        UserDefaults.standard.set(hz, forKey: "referenceHz")
        samples = shifted(samples, by: offset - old)
        refreshFilter()
        updateRange()
    }

    func analyze() -> VoiceReport {
        let times = samples.map(\.time)
        let pitches = samples.map { $0.midi ?? .nan }
        return voice_analyze(times, pitches, Int32(samples.count))
    }
    private var playbackStartedAt: Date?
    private var tapInstalled = false
    private let metronome = Metronome()
    private let keyTone = KeyTonePlayer()
    private var pressedKey: Int?

    var isSessionActive: Bool { isRecording || isPaused }
    var chartSamples: [PitchSample] { curveFilterEnabled ? filteredSamples : samples }
    var audioFileURL: URL? { audioURL }
    var canExportMidi: Bool { chartSamples.contains { $0.midi != nil } }

    func exportMidi() -> URL? {
        guard let data = MidiExport.data(samples: chartSamples, bpm: metronomeBPM, beatsPerBar: beatsPerBar) else {
            statusText = String(localized: "还没有可导出的音高")
            return nil
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(AppName.display)-melody.mid")
        do {
            try data.write(to: url, options: .atomic)
            statusText = String(localized: "已生成 MIDI") + " \(Int(metronomeBPM)) BPM"
            return url
        } catch {
            statusText = String(localized: "MIDI 导出失败")
            return nil
        }
    }

    init() {
        savedTakes = SessionStore.load()
        updateFreeHistory()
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

    func newTake() {
        stopPlayback()
        stopCapture()
        samples = []
        filteredSamples = []
        pcm = []
        sampleCursor = 0
        elapsed = 0
        playhead = nil
        currentNote = "—"
        currentHz = 0
        rangeText = String(localized: "音域") + " —"
        statusText = String(localized: "点中间按钮开始录制")
        audioURL = nil
        followLive = true
        isPaused = false
        midiCenter = 64
        semitonesVisible = 24
    }

    func pauseSession() {
        guard isRecording else { return }
        if audioEngine.isRunning {
            audioEngine.pause()
        }
        isRecording = false
        isPaused = true
        currentNote = "—"
        currentHz = 0
        statusText = String(localized: "已暂停，点中间继续，或点结束")
    }

    func resumeSession() {
        guard isPaused else { return }
        do {
            try audioEngine.start()
            isPaused = false
            isRecording = true
            statusText = String(localized: "正在录音，曲线会跟着声音走")
        } catch {
            statusText = String(localized: "无法继续录音")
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
            statusText = String(localized: "还没有可保存的录音")
            return
        }
        guard FileManager.default.fileExists(atPath: audioURL.path) else {
            statusText = String(localized: "录音文件不存在")
            return
        }
        if savedTakes.contains(where: { $0.audioFileName == audioURL.lastPathComponent }) {
            statusText = String(localized: "这段录音已保存")
            return
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        let take = SavedTake(
            title: String(localized: "录音") + " \(formatter.string(from: Date()))",
            createdAt: Date(),
            samples: shifted(samples, by: -offset),
            audioFileName: audioURL.lastPathComponent
        )
        do {
            try SessionStore.save(take)
        } catch {
            savedTakes = SessionStore.load()
            statusText = String(localized: "保存失败") + " · \(error.localizedDescription)"
            return
        }
        savedTakes = SessionStore.load()
        statusText = String(localized: "已保存") + " \(take.title)"
    }

    func renameTake(_ id: UUID, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var take = savedTakes.first(where: { $0.id == id }) else { return }
        take.title = trimmed
        do {
            try SessionStore.save(take)
        } catch {
            savedTakes = SessionStore.load()
            statusText = String(localized: "重命名失败") + " · \(error.localizedDescription)"
            return
        }
        savedTakes = SessionStore.load()
    }

    func deleteTakes(_ ids: Set<UUID>) {
        let removing = savedTakes.filter { ids.contains($0.id) }
        guard !removing.isEmpty else { return }
        let names = Set(removing.map(\.audioFileName))
        do {
            try SessionStore.delete(removing)
        } catch {
            savedTakes = SessionStore.load()
            statusText = String(localized: "删除失败") + " · \(error.localizedDescription)"
            return
        }
        savedTakes = SessionStore.load()
        if let name = audioURL?.lastPathComponent, names.contains(name),
           !savedTakes.contains(where: { $0.audioFileName == name }) {
            newTake()
        }
        statusText = removing.count == 1 ? String(localized: "已删除录音记录") : String(localized: "已删除的录音数量") + " \(removing.count)"
    }

    func open(_ take: SavedTake) {
        stopPlayback()
        stopCapture()
        samples = shifted(take.samples, by: offset)
        currentHz = 0
        currentNote = "—"
        refreshFilter()
        elapsed = take.samples.last?.time ?? 0
        audioURL = SessionStore.audioURL(for: take)
        playhead = 0
        followLive = false
        updateRange()
        fitVisibleRange()
        statusText = String(localized: "已打开") + " \(take.title)"
    }

    private func startMicrophone() {
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                guard granted else {
                    self.statusText = String(localized: "需要麦克风权限才能检测音高")
                    return
                }
                self.beginCapture()
            }
        }
    }

    private func beginCapture() {
        stopPlayback()
        do {
            let session = AVAudioSession.sharedInstance()
            // defaultToSpeaker is valid only with playAndRecord. Pairing it with .record throws,
            // so the microphone never starts and the screen stays on the idle prompt.
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .mixWithOthers])
            try session.setPreferredSampleRate(48_000)
            try session.setActive(true)
            newTake()
            if audioEngine.isRunning {
                audioEngine.stop()
            }
            audioEngine.reset()
            tapInstalled = false

            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.channelCount > 0, format.sampleRate > 0 else {
                statusText = String(localized: "无法启动麦克风")
                return
            }
            sampleRate = format.sampleRate
            ensureDetector(sampleRate: Float(sampleRate))
            input.installTap(onBus: 0, bufferSize: 512, format: format) { [weak self] buffer, _ in
                guard let channel = buffer.floatChannelData?[0] else { return }
                let count = Int(buffer.frameLength)
                guard count > 0 else { return }
                let block = Array(UnsafeBufferPointer(start: channel, count: count))
                Task { @MainActor in
                    if self?.isRecording == true { self?.consume(block) }
                }
            }
            tapInstalled = true
            try audioEngine.start()
            isRecording = true
            isPaused = false
            statusText = String(localized: "正在录音，曲线会跟着声音走")
        } catch {
            statusText = String(localized: "无法启动麦克风")
            isRecording = false
        }
    }

    private func stopRecording() {
        stopCapture()
        finishTake()
    }

    private func stopCapture() {
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        isRecording = false
        isPaused = false
        currentHz = 0
        currentNote = "—"
        if let detector {
            pitch_detector_reset(detector)
        }
    }

    private func finishTake() {
        guard !pcm.isEmpty else {
            statusText = String(localized: "没有录到声音")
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
            statusText = String(localized: "录音结束，可播放回看，也可左右拖动和双指缩放")
        } catch {
            statusText = String(localized: "录音保存失败")
        }
    }

    private func startPlayback() {
        guard let audioURL else {
            statusText = String(localized: "还没有可播放的录音")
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
            statusText = String(localized: "正在回放")
            playTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.tickPlayback()
                }
            }
        } catch {
            statusText = String(localized: "无法播放录音")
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
            statusText = String(localized: "回放结束")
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
        if let detector { pitch_detector_destroy(detector) }
        detector = pitch_detector_create(sampleRate)
    }

    private func consume(_ block: [Float], importing: Bool = false) {
        guard let detector else { return }
        if !importing { pcm.append(contentsOf: block) }
        sampleCursor += block.count
        let reading = block.withUnsafeBufferPointer { buffer in
            pitch_detector_process(detector, buffer.baseAddress, Int32(buffer.count))
        }
        let time = Double(sampleCursor) / sampleRate
        elapsed = time
        if importing {
            let midi = reading.voiced != 0 ? PitchMath.midi(fromHz: reading.frequency_hz) + offset : nil
            samples.append(PitchSample(time: time, midi: midi))
            return
        }
        if reading.voiced != 0 {
            let midi = PitchMath.midi(fromHz: reading.frequency_hz) + offset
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
        if isRecording { publishCurrentPitch() }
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
        keyTone.play(midi: midi, reference: reference)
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
                consume(Array(decoded.samples[cursor..<end]), importing: true)
                cursor = end
            }
            refreshFilter()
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
            statusText = String(localized: "已从音频文件识别音高")
        } catch {
            statusText = String(localized: "无法识别这个音频文件")
        }
    }

    private func startMetronome() {
        let session = AVAudioSession.sharedInstance()
        if isRecording || isPaused {
            try? session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .mixWithOthers])
        } else {
            try? session.setCategory(.playback, options: [.mixWithOthers])
        }
        try? session.setActive(true)
        metronome.start(bpm: metronomeBPM, beatsPerBar: beatsPerBar)
        metronomeRunning = true
        statusText = String(localized: "节拍器") + " \(Int(metronomeBPM)) BPM"
    }

    private func refreshFilter() {
        filteredSamples = curveFilterEnabled ? CurveFilter.apply(samples) : []
    }

    private func publishCurrentPitch() {
        guard let midi = chartSamples.last?.midi else {
            currentNote = "—"
            currentHz = 0
            return
        }
        currentNote = PitchMath.noteName(midi: midi)
        currentHz = Float(Double(reference) * pow(2.0, (midi - 69.0) / 12.0))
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
            rangeText = String(localized: "音域") + " —"
            return
        }
        rangeText = String(localized: "音域") + " \(PitchMath.noteName(midi: low)) – \(PitchMath.noteName(midi: high))"
    }
}
