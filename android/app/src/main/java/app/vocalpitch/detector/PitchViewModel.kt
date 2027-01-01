package app.vocalpitch.detector

import android.app.Application
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaPlayer
import android.media.MediaRecorder
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID
import kotlin.math.pow

data class PitchUiState(
    val samples: List<PitchSample> = emptyList(),
    val reference: Int = 440,
    val currentNote: String = "—",
    val currentHz: Float = 0f,
    val currentCents: Double = 0.0,
    val rangeText: String = "—",
    val statusText: String = "",
    val recording: Boolean = false,
    val paused: Boolean = false,
    val playing: Boolean = false,
    val elapsed: Double = 0.0,
    val playhead: Double? = null,
    val followLive: Boolean = true,
    val savedTakes: List<SavedTake> = emptyList(),
    val curveFilterEnabled: Boolean = false,
    val beatGridEnabled: Boolean = false,
    val metronomeBPM: Double = 80.0,
    val beatsPerBar: Int = 4,
    val metronomeRunning: Boolean = false,
    val keyboardSize: KeyboardSize = KeyboardSize.Small,
    val lockVertical: Boolean = false,
    val filteredSamples: List<PitchSample> = emptyList(),
    val viewportToken: Int = 0,
) {
    val chartSamples: List<PitchSample>
        get() = if (curveFilterEnabled) filteredSamples else samples
}

class PitchViewModel(application: Application) : AndroidViewModel(application) {
    private fun message(id: Int) = getApplication<Application>().getString(id)
    private val store = SessionStore(application)
    private val preferences = application.getSharedPreferences("pitch-detector", Application.MODE_PRIVATE)
    private val _state = MutableStateFlow(
        PitchUiState(
            statusText = message(R.string.tap_record),
            reference = preferences.getInt("referenceHz", 440).coerceIn(420, 460),
            savedTakes = store.load(),
            curveFilterEnabled = preferences.getBoolean("curveFilter", false),
            beatGridEnabled = preferences.getBoolean("beatGrid", false),
            metronomeBPM = preferences.getFloat("bpm", 80f).toDouble(),
            beatsPerBar = preferences.getInt("beatsPerBar", 4),
            keyboardSize = KeyboardSize.entries.firstOrNull { it.name == preferences.getString("keyboardSize", null) } ?: KeyboardSize.Small,
            lockVertical = preferences.getBoolean("lockVertical", false),
        ),
    )
    val state: StateFlow<PitchUiState> = _state

    private var captureJob: Job? = null
    private var playJob: Job? = null
    private var recorder: AudioRecord? = null
    private var player: MediaPlayer? = null
    private var writer: WavWriter? = null
    private val captureLock = Any()
    private var rawCurve = LiveCurve()
    private var liveFilter = LiveCurve()
    private var sampleCursor = 0L
    private var audioFile: File? = null
    private val metronome = Metronome(viewModelScope)
    private val keyTone = KeyTonePlayer()
    private val keyToneThread = java.util.concurrent.Executors.newSingleThreadExecutor()
    private var pressedKey: Int? = null
    private var activeSampleRate = SAMPLE_RATE

    fun onPermissionResult(granted: Boolean) {
        if (!granted) {
            _state.update { it.copy(statusText = message(R.string.mic_required)) }
            return
        }
        startMicrophone()
    }

    fun toggleRecordPause() {
        val state = _state.value
        when {
            state.recording -> pauseSession()
            state.paused -> resumeSession()
            else -> startMicrophone()
        }
    }

    fun endSession() {
        if (_state.value.recording || _state.value.paused) stopRecording()
    }

    fun newTake() {
        stopPlayback()
        stopCapture()
        rawCurve = LiveCurve()
        liveFilter = LiveCurve()
        sampleCursor = 0L
        audioFile = null
        _state.update {
            it.copy(
                samples = emptyList(),
                filteredSamples = emptyList(),
                currentNote = "—",
                currentHz = 0f,
                rangeText = "—",
                statusText = message(R.string.tap_record),
                recording = false,
                paused = false,
                playing = false,
                elapsed = 0.0,
                playhead = null,
                followLive = true,
            )
        }
    }

    fun pauseSession() {
        if (!_state.value.recording) return
        synchronized(captureLock) { captureJob?.cancel() }
        captureJob = null
        recorder?.run {
            try {
                stop()
            } catch (_: IllegalStateException) {
            }
        }
        _state.update {
            it.copy(
                recording = false,
                paused = true,
                currentNote = "—",
                currentHz = 0f,
                statusText = message(R.string.paused_hint),
            )
        }
    }

    fun resumeSession() {
        if (!_state.value.paused) return
        val audioRecord = recorder ?: return
        audioRecord.startRecording()
        _state.update { it.copy(recording = true, paused = false, statusText = message(R.string.tracking)) }
        startMicLoop(audioRecord)
    }

    private fun startMicLoop(audioRecord: AudioRecord) {
        captureJob = viewModelScope.launch(Dispatchers.Default) {
            val shorts = ShortArray(BLOCK_SIZE)
            while (isActive) {
                val read = audioRecord.read(shorts, 0, shorts.size)
                try {
                    synchronized(captureLock) {
                        if (!isActive) return@launch
                        if (read < 0) throw java.io.IOException("AudioRecord: $read")
                        if (read > 0) {
                            val block = FloatArray(read) { index -> shorts[index] / 32768f }
                            checkNotNull(writer).append(block)
                            consume(block)
                        }
                    }
                } catch (error: java.io.IOException) {
                    viewModelScope.launch(Dispatchers.Main) {
                        if (recorder === audioRecord) {
                            stopCapture()
                            _state.update { it.copy(statusText = message(R.string.record_failed)) }
                        }
                    }
                    return@launch
                }
            }
        }
    }

    fun togglePlayback() {
        if (_state.value.playing) stopPlayback() else startPlayback()
    }

    fun saveCurrentTake(): Boolean {
        val file = audioFile
        val samples = _state.value.samples
        if (file == null || samples.isEmpty()) {
            _state.update { it.copy(statusText = message(R.string.no_save)) }
            return false
        }
        if (!file.isFile || _state.value.savedTakes.any { it.audioFileName == file.name }) {
            _state.update { it.copy(statusText = if (file.isFile) message(R.string.already_saved) else message(R.string.missing)) }
            return false
        }
        val title = message(R.string.take) + " " + SimpleDateFormat("MM-dd HH:mm", Locale.getDefault()).format(Date())
        if (!changeRecords(message(R.string.save)) {
            store.save(
                SavedTake(
                    id = UUID.randomUUID().toString(),
                    title = title,
                    createdAt = System.currentTimeMillis(),
                    samples = samples.shifted(-tuningOffset(state.value.reference)),
                    audioFileName = file.name,
                ),
            )
        }) return false
        _state.update { it.copy(savedTakes = store.load(), statusText = message(R.string.saved) + " $title") }
        return true
    }

    private fun changeRecords(action: String, change: () -> Unit): Boolean {
        return runCatching(change).onFailure {
            _state.update { it.copy(savedTakes = store.load(), statusText = action + " · " + message(R.string.storage_error)) }
        }.isSuccess
    }

    fun renameTake(id: String, title: String) {
        val trimmed = title.trim()
        if (trimmed.isEmpty()) return
        val take = _state.value.savedTakes.firstOrNull { it.id == id } ?: return
        if (!changeRecords(message(R.string.rename)) { store.save(take.copy(title = trimmed)) }) return
        _state.update { it.copy(savedTakes = store.load()) }
    }

    fun deleteTakes(ids: Set<String>) {
        val removing = _state.value.savedTakes.filter { it.id in ids }
        if (removing.isEmpty()) return
        if (!changeRecords(message(R.string.delete)) { store.delete(removing) }) return
        val opened = audioFile?.name in removing.map { it.audioFileName }.toSet()
        if (opened && audioFile?.exists() == false) newTake()
        val message = if (removing.size == 1) message(R.string.deleted) else message(R.string.deleted_count) + " ${removing.size}"
        _state.update { it.copy(savedTakes = store.load(), statusText = message) }
    }

    fun open(take: SavedTake) {
        stopPlayback()
        stopCapture()
        audioFile = store.audioFile(take)
        val calibrated = take.samples.shifted(tuningOffset(state.value.reference))
        val filtered = CurveFilter.apply(calibrated)
        _state.update {
            it.copy(
                samples = calibrated,
                currentHz = 0f,
                currentNote = "—",
                filteredSamples = filtered,
                elapsed = take.samples.lastOrNull()?.time ?: 0.0,
                playhead = 0.0,
                followLive = false,
                rangeText = rangeText(if (it.curveFilterEnabled) filtered else calibrated),
                statusText = message(R.string.opened) + " ${take.title}",
                viewportToken = it.viewportToken + 1,
            )
        }
    }

    fun userMovedChart() {
        _state.update { it.copy(followLive = false) }
    }

    private fun startMicrophone() {
        newTake()
        val opened = try {
            openRecorder()
        } catch (error: SecurityException) {
            _state.update { it.copy(statusText = message(R.string.mic_required)) }
            return
        }
        if (opened == null) {
            _state.update { it.copy(statusText = message(R.string.mic_error)) }
            return
        }
        val (audioRecord, sampleRate) = opened
        val wav = try {
            WavWriter(store.newAudioFile("${UUID.randomUUID()}.wav"), sampleRate)
        } catch (error: java.io.IOException) {
            audioRecord.release()
            _state.update { it.copy(statusText = message(R.string.create_error)) }
            return
        }
        activeSampleRate = sampleRate
        PitchNative.create(sampleRate.toFloat())
        writer = wav
        recorder = audioRecord
        try {
            audioRecord.startRecording()
            check(audioRecord.recordingState == AudioRecord.RECORDSTATE_RECORDING)
        } catch (error: IllegalStateException) {
            stopCapture()
            _state.update { it.copy(statusText = message(R.string.mic_error)) }
            return
        } catch (error: SecurityException) {
            stopCapture()
            _state.update { it.copy(statusText = message(R.string.mic_required)) }
            return
        }
        _state.update { it.copy(recording = true, paused = false, statusText = message(R.string.tracking)) }
        startMicLoop(audioRecord)
    }

    // Float capture is missing on a lot of phones, and VOICE_RECOGNITION can come back silent.
    // 16-bit mic input is the format every device actually records.
    private fun openRecorder(): Pair<AudioRecord, Int>? {
        for (rate in intArrayOf(48_000, 44_100, 16_000)) {
            val minBuffer = AudioRecord.getMinBufferSize(
                rate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
            )
            if (minBuffer <= 0) continue
            val audioRecord = AudioRecord(
                MediaRecorder.AudioSource.MIC,
                rate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                minBuffer * 2,
            )
            if (audioRecord.state == AudioRecord.STATE_INITIALIZED) return audioRecord to rate
            audioRecord.release()
        }
        return null
    }

    private fun stopRecording() {
        stopCapture(keepAudio = true)
        finishTake()
    }

    private fun stopCapture(keepAudio: Boolean = false) {
        synchronized(captureLock) { captureJob?.cancel() }
        captureJob = null
        recorder?.run {
            try {
                stop()
            } catch (_: IllegalStateException) {
            }
            release()
        }
        recorder = null
        if (!keepAudio) writer?.let {
            writer = null
            runCatching { it.close() }
            it.file.delete()
        }
        PitchNative.reset()
        _state.update { it.copy(recording = false, paused = false) }
    }

    private fun finishTake() {
        val recording = writer ?: return
        writer = null
        val closed = runCatching { recording.close() }.isSuccess
        if (!closed || sampleCursor == 0L) {
            recording.file.delete()
            _state.update { it.copy(statusText = if (closed) message(R.string.no_sound) else message(R.string.write_error)) }
            return
        }
        audioFile = recording.file
        _state.update {
            val filtered = if (it.curveFilterEnabled) CurveFilter.apply(it.samples) else emptyList()
            it.copy(
                filteredSamples = filtered,
                currentHz = 0f, currentNote = "—",
                playhead = 0.0,
                followLive = false,
                rangeText = rangeText(if (it.curveFilterEnabled) filtered else it.samples),
                statusText = message(R.string.finished),
            )
        }
    }

    private fun startPlayback() {
        val file = audioFile ?: run {
            _state.update { it.copy(statusText = message(R.string.no_play)) }
            return
        }
        val mediaPlayer = MediaPlayer()
        try {
            mediaPlayer.setDataSource(file.absolutePath)
            mediaPlayer.prepare()
            mediaPlayer.start()
        } catch (error: Exception) {
            mediaPlayer.release()
            _state.update { it.copy(statusText = message(R.string.play_error)) }
            return
        }
        player = mediaPlayer
        _state.update { it.copy(playing = true, statusText = message(R.string.playback)) }
        playJob = viewModelScope.launch {
            while (isActive && mediaPlayer.isPlaying) {
                _state.update { it.copy(playhead = mediaPlayer.currentPosition / 1000.0) }
                delay(30)
            }
            stopPlayback()
            _state.update { it.copy(statusText = message(R.string.played)) }
        }
    }

    private fun stopPlayback() {
        playJob?.cancel()
        playJob = null
        player?.release()
        player = null
        _state.update { it.copy(playing = false) }
    }

    private fun consume(block: FloatArray, publish: Boolean = true) {
        sampleCursor += block.size
        val reading = PitchNative.process(block) ?: return
        val time = sampleCursor / activeSampleRate.toDouble()
        val midi = if (reading.voiced) PitchMath.midi(reading.frequencyHz) + tuningOffset(state.value.reference) else null
        rawCurve.append(PitchSample(time, midi))
        if (!publish) return
        val samples = rawCurve.snapshot()
        val filtered = if (_state.value.curveFilterEnabled) liveFilter.filter(samples) else null
        _state.update { current ->
            val shown = filtered ?: samples
            val shownMidi = shown.lastOrNull()?.midi
            if (shownMidi != null && midi != null) {
                current.copy(
                    samples = samples,
                    filteredSamples = filtered ?: emptyList(),
                    elapsed = time,
                    currentNote = PitchMath.noteName(shownMidi),
                    currentHz = (current.reference * 2.0.pow((shownMidi - 69.0) / 12.0)).toFloat(),
                    currentCents = PitchMath.cents(shownMidi),
                    rangeText = shown.range,
                )
            } else {
                current.copy(
                    samples = samples,
                    filteredSamples = filtered ?: emptyList(),
                    elapsed = time,
                    currentNote = "—",
                    currentHz = 0f,
                )
            }
        }
    }

    fun tune(hz: Int) {
        val old = state.value
        if (old.recording || old.paused || hz !in 420..460 || hz == old.reference) return
        val samples = old.samples.shifted(tuningOffset(hz) - tuningOffset(old.reference))
        val filtered = if (old.curveFilterEnabled) CurveFilter.apply(samples) else emptyList()
        preferences.edit().putInt("referenceHz", hz).apply()
        _state.update {
            it.copy(reference = hz, samples = samples, filteredSamples = filtered,
                rangeText = rangeText(if (it.curveFilterEnabled) filtered else samples),
                currentHz = 0f, currentNote = "—")
        }
    }

    private fun rangeText(samples: List<PitchSample>): String {
        val voiced = samples.mapNotNull { it.midi }
        val low = voiced.minOrNull() ?: return "—"
        val high = voiced.maxOrNull() ?: return "—"
        return "${PitchMath.noteName(low)} – ${PitchMath.noteName(high)}"
    }

    fun setCurveFilter(enabled: Boolean) {
        preferences.edit().putBoolean("curveFilter", enabled).apply()
        synchronized(captureLock) {
            _state.update {
                val filtered = if (enabled) CurveFilter.apply(it.samples) else emptyList()
                it.copy(
                    curveFilterEnabled = enabled,
                    filteredSamples = filtered,
                    rangeText = rangeText(if (enabled) filtered else it.samples),
                )
            }
        }
    }

    fun setBeatGrid(enabled: Boolean) {
        preferences.edit().putBoolean("beatGrid", enabled).apply()
        _state.update { it.copy(beatGridEnabled = enabled) }
    }

    fun setMetronomeBPM(bpm: Double) {
        val next = bpm.coerceIn(40.0, 208.0)
        preferences.edit().putFloat("bpm", next.toFloat()).apply()
        _state.update { it.copy(metronomeBPM = next) }
        if (_state.value.metronomeRunning) startMetronome()
    }

    fun setBeatsPerBar(beats: Int) {
        preferences.edit().putInt("beatsPerBar", beats).apply()
        _state.update { it.copy(beatsPerBar = beats) }
        if (_state.value.metronomeRunning) startMetronome()
    }

    fun toggleMetronome() {
        if (_state.value.metronomeRunning) {
            metronome.stop()
            _state.update { it.copy(metronomeRunning = false) }
        } else {
            startMetronome()
        }
    }

    fun setKeyboardSize(size: KeyboardSize) {
        preferences.edit().putString("keyboardSize", size.name).apply()
        _state.update { it.copy(keyboardSize = size) }
    }

    fun setLockVertical(locked: Boolean) {
        preferences.edit().putBoolean("lockVertical", locked).apply()
        _state.update { it.copy(lockVertical = locked) }
    }

    fun playKey(midi: Int) {
        if (pressedKey == midi) return
        pressedKey = midi
        val reference = state.value.reference
        // Tone synthesis used to run on the UI thread and held back the key highlight.
        keyToneThread.execute { keyTone.play(midi, reference) }
    }

    fun releaseKey() {
        pressedKey = null
        keyToneThread.execute { keyTone.stop() }
    }

    fun importAudio(uri: android.net.Uri) {
        stopPlayback()
        stopCapture()
        viewModelScope.launch(Dispatchers.Default) {
            runCatching {
                val decoded = AudioFileDecoder.decode(getApplication(), uri)
                val destination = store.newAudioFile("${UUID.randomUUID()}.wav")
                store.writeWav(decoded.samples, decoded.sampleRate, destination)
                launch(Dispatchers.Main) {
                    newTake()
                    activeSampleRate = decoded.sampleRate
                    PitchNative.create(decoded.sampleRate.toFloat())
                    var cursor = 0
                    while (cursor < decoded.samples.size) {
                        val end = minOf(decoded.samples.size, cursor + BLOCK_SIZE)
                        consume(decoded.samples.copyOfRange(cursor, end), publish = false)
                        cursor = end
                    }
                    audioFile = destination
                    val samples = rawCurve.snapshot()
                    val filtered = if (_state.value.curveFilterEnabled) CurveFilter.apply(samples) else emptyList()
                    _state.update {
                        it.copy(
                            samples = samples,
                            filteredSamples = filtered,
                            elapsed = sampleCursor / activeSampleRate.toDouble(),
                            playhead = 0.0,
                            followLive = false,
                            rangeText = rangeText(if (it.curveFilterEnabled) filtered else samples),
                            statusText = message(R.string.imported),
                            viewportToken = it.viewportToken + 1,
                        )
                    }
                }
            }.onFailure {
                _state.update { state -> state.copy(statusText = message(R.string.import_failed)) }
            }
        }
    }

    fun currentAudioFile(): File? = audioFile

    private fun startMetronome() {
        val state = _state.value
        metronome.start(state.metronomeBPM, state.beatsPerBar)
        _state.update { it.copy(metronomeRunning = true, statusText = message(R.string.metronome) + " ${state.metronomeBPM.toInt()} BPM") }
    }

    override fun onCleared() {
        metronome.stop()
        keyToneThread.execute { keyTone.stop() }
        keyToneThread.shutdown()
        stopPlayback()
        stopCapture()
        PitchNative.destroy()
        super.onCleared()
    }

    companion object {
        private const val SAMPLE_RATE = 48_000
        private const val BLOCK_SIZE = 960
    }
}
