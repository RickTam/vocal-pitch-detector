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
    val currentNote: String = "—",
    val currentHz: Float = 0f,
    val currentCents: Double = 0.0,
    val rangeText: String = "音域 —",
    val statusText: String = "点中间按钮开始录制",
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
    private val store = SessionStore(application)
    private val preferences = application.getSharedPreferences("pitch-detector", Application.MODE_PRIVATE)
    private val _state = MutableStateFlow(
        PitchUiState(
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
    private val pcm = ArrayList<Float>()
    private var sampleCursor = 0
    private var audioFile: File? = null
    private var lastVoicedMidi: Double? = null
    private val metronome = Metronome(viewModelScope)
    private val keyTone = KeyTonePlayer()
    private var pressedKey: Int? = null
    private var activeSampleRate = SAMPLE_RATE

    fun onPermissionResult(granted: Boolean) {
        if (!granted) {
            _state.update { it.copy(statusText = "需要麦克风权限才能检测音高") }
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
        pcm.clear()
        sampleCursor = 0
        audioFile = null
        lastVoicedMidi = null
        _state.update {
            it.copy(
                samples = emptyList(),
                filteredSamples = emptyList(),
                currentNote = "—",
                currentHz = 0f,
                rangeText = "音域 —",
                statusText = "点中间按钮开始录制",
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
        captureJob?.cancel()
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
                statusText = "已暂停，点中间继续，或点结束",
            )
        }
    }

    fun resumeSession() {
        if (!_state.value.paused) return
        val audioRecord = recorder ?: return
        audioRecord.startRecording()
        _state.update { it.copy(recording = true, paused = false, statusText = "正在录音，曲线会跟着声音走") }
        startMicLoop(audioRecord)
    }

    private fun startMicLoop(audioRecord: AudioRecord) {
        captureJob = viewModelScope.launch(Dispatchers.Default) {
            val buffer = FloatArray(BLOCK_SIZE)
            while (isActive) {
                val read = audioRecord.read(buffer, 0, buffer.size, AudioRecord.READ_BLOCKING)
                if (read > 0) {
                    consume(if (read == buffer.size) buffer else buffer.copyOf(read))
                }
            }
        }
    }

    fun togglePlayback() {
        if (_state.value.playing) stopPlayback() else startPlayback()
    }

    fun saveCurrentTake() {
        val file = audioFile
        val samples = _state.value.samples
        if (file == null || samples.isEmpty()) {
            _state.update { it.copy(statusText = "还没有可保存的录音") }
            return
        }
        val title = "录音 " + SimpleDateFormat("MM-dd HH:mm", Locale.CHINA).format(Date())
        store.save(
            SavedTake(
                id = UUID.randomUUID().toString(),
                title = title,
                createdAt = System.currentTimeMillis(),
                samples = samples,
                audioFileName = file.name,
            ),
        )
        _state.update { it.copy(savedTakes = store.load(), statusText = "已保存 $title") }
    }

    fun renameTake(id: String, title: String) {
        val trimmed = title.trim()
        if (trimmed.isEmpty()) return
        val take = _state.value.savedTakes.firstOrNull { it.id == id } ?: return
        store.save(take.copy(title = trimmed))
        _state.update { it.copy(savedTakes = store.load()) }
    }

    fun deleteTakes(ids: Set<String>) {
        val removing = _state.value.savedTakes.filter { it.id in ids }
        if (removing.isEmpty()) return
        store.delete(removing)
        val opened = audioFile?.name in removing.map { it.audioFileName }.toSet()
        if (opened) newTake()
        val message = if (removing.size == 1) "已删除录音记录" else "已删除 ${removing.size} 条录音记录"
        _state.update { it.copy(savedTakes = store.load(), statusText = message) }
    }

    fun open(take: SavedTake) {
        stopPlayback()
        stopCapture()
        audioFile = store.audioFile(take)
        _state.update {
            it.copy(
                samples = take.samples,
                filteredSamples = CurveFilter.apply(take.samples),
                elapsed = take.samples.lastOrNull()?.time ?: 0.0,
                playhead = 0.0,
                followLive = false,
                rangeText = rangeText(if (it.curveFilterEnabled) CurveFilter.apply(take.samples) else take.samples),
                statusText = "已打开 ${take.title}",
                viewportToken = it.viewportToken + 1,
            )
        }
    }

    fun userMovedChart() {
        _state.update { it.copy(followLive = false) }
    }

    private fun startMicrophone() {
        newTake()
        val minBuffer = AudioRecord.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_FLOAT,
        )
        if (minBuffer <= 0) {
            _state.update { it.copy(statusText = "无法启动麦克风") }
            return
        }
        val audioRecord = AudioRecord(
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_FLOAT,
            minBuffer * 2,
        )
        if (audioRecord.state != AudioRecord.STATE_INITIALIZED) {
            audioRecord.release()
            _state.update { it.copy(statusText = "无法启动麦克风") }
            return
        }
        activeSampleRate = SAMPLE_RATE
        PitchNative.create(SAMPLE_RATE.toFloat())
        recorder = audioRecord
        audioRecord.startRecording()
        _state.update { it.copy(recording = true, paused = false, statusText = "正在录音，曲线会跟着声音走") }
        startMicLoop(audioRecord)
    }

    private fun stopRecording() {
        stopCapture()
        finishTake()
    }

    private fun stopCapture() {
        captureJob?.cancel()
        captureJob = null
        recorder?.run {
            try {
                stop()
            } catch (_: IllegalStateException) {
            }
            release()
        }
        recorder = null
        PitchNative.reset()
        _state.update { it.copy(recording = false, paused = false) }
    }

    private fun finishTake() {
        if (pcm.isEmpty()) {
            _state.update { it.copy(statusText = "没有录到声音") }
            return
        }
        val file = store.newAudioFile("${UUID.randomUUID()}.wav")
        store.writeWav(pcm.toFloatArray(), SAMPLE_RATE, file)
        audioFile = file
        _state.update {
            it.copy(
                playhead = 0.0,
                followLive = false,
                rangeText = rangeText(it.samples),
                statusText = "录音结束，可播放回看，也可左右拖动和双指缩放",
            )
        }
    }

    private fun startPlayback() {
        val file = audioFile ?: run {
            _state.update { it.copy(statusText = "还没有可播放的录音") }
            return
        }
        val mediaPlayer = MediaPlayer()
        mediaPlayer.setDataSource(file.absolutePath)
        mediaPlayer.prepare()
        mediaPlayer.start()
        player = mediaPlayer
        _state.update { it.copy(playing = true, statusText = "正在回放") }
        playJob = viewModelScope.launch {
            while (isActive && mediaPlayer.isPlaying) {
                _state.update { it.copy(playhead = mediaPlayer.currentPosition / 1000.0) }
                delay(30)
            }
            stopPlayback()
            _state.update { it.copy(statusText = "回放结束") }
        }
    }

    private fun stopPlayback() {
        playJob?.cancel()
        playJob = null
        player?.release()
        player = null
        _state.update { it.copy(playing = false) }
    }

    private fun consume(block: FloatArray) {
        block.forEach { pcm.add(it) }
        sampleCursor += block.size
        val reading = PitchNative.process(block) ?: return
        val time = sampleCursor / activeSampleRate.toDouble()
        _state.update { current ->
            val midi = if (reading.voiced) correctedMidi(PitchMath.midi(reading.frequencyHz)) else null
            val samples = current.samples + PitchSample(time, midi)
            val filtered = if (current.curveFilterEnabled) CurveFilter.apply(samples) else current.filteredSamples
            val shown = if (current.curveFilterEnabled) filtered else samples
            val shownMidi = shown.lastOrNull { it.midi != null }?.midi
            if (shownMidi != null && midi != null) {
                current.copy(
                    samples = samples,
                    filteredSamples = filtered,
                    elapsed = time,
                    currentNote = PitchMath.noteName(shownMidi),
                    currentHz = (440.0 * 2.0.pow((shownMidi - 69.0) / 12.0)).toFloat(),
                    currentCents = PitchMath.cents(shownMidi),
                    rangeText = rangeText(shown),
                )
            } else {
                current.copy(
                    samples = samples,
                    filteredSamples = filtered,
                    elapsed = time,
                    currentNote = "—",
                    currentHz = 0f,
                )
            }
        }
    }

    private fun correctedMidi(midi: Double): Double {
        val last = lastVoicedMidi
        var corrected = midi
        if (last != null) {
            val delta = midi - last
            if (kotlin.math.abs(kotlin.math.abs(delta) - 12) < 1.2) {
                corrected = midi - if (delta > 0) 12 else -12
            }
        }
        lastVoicedMidi = corrected
        return corrected
    }

    private fun rangeText(samples: List<PitchSample>): String {
        val voiced = samples.mapNotNull { it.midi }
        val low = voiced.minOrNull() ?: return "音域 —"
        val high = voiced.maxOrNull() ?: return "音域 —"
        return "音域 ${PitchMath.noteName(low)} – ${PitchMath.noteName(high)}"
    }

    fun setCurveFilter(enabled: Boolean) {
        preferences.edit().putBoolean("curveFilter", enabled).apply()
        _state.update {
            val filtered = CurveFilter.apply(it.samples)
            it.copy(
                curveFilterEnabled = enabled,
                filteredSamples = filtered,
                rangeText = rangeText(if (enabled) filtered else it.samples),
            )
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
        keyTone.play(midi)
    }

    fun releaseKey() {
        pressedKey = null
        keyTone.stop()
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
                        consume(decoded.samples.copyOfRange(cursor, end))
                        cursor = end
                    }
                    audioFile = destination
                    _state.update {
                        it.copy(
                            playhead = 0.0,
                            followLive = false,
                            rangeText = rangeText(it.chartSamples),
                            statusText = "已从音频文件识别音高",
                            viewportToken = it.viewportToken + 1,
                        )
                    }
                }
            }.onFailure {
                _state.update { state -> state.copy(statusText = "无法识别这个音频文件") }
            }
        }
    }

    fun currentAudioFile(): File? = audioFile

    private fun startMetronome() {
        val state = _state.value
        metronome.start(state.metronomeBPM, state.beatsPerBar)
        _state.update { it.copy(metronomeRunning = true, statusText = "节拍器 ${state.metronomeBPM.toInt()} BPM") }
    }

    override fun onCleared() {
        metronome.stop()
        keyTone.stop()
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
