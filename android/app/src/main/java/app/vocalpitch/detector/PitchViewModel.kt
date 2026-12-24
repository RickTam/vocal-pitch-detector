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
import kotlin.math.PI
import kotlin.math.pow
import kotlin.math.sin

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
)

class PitchViewModel(application: Application) : AndroidViewModel(application) {
    private val store = SessionStore(application)
    private val _state = MutableStateFlow(PitchUiState(savedTakes = store.load()))
    val state: StateFlow<PitchUiState> = _state

    private var captureJob: Job? = null
    private var playJob: Job? = null
    private var recorder: AudioRecord? = null
    private var player: MediaPlayer? = null
    private val pcm = ArrayList<Float>()
    private var sampleCursor = 0
    private var audioFile: File? = null
    private var lastVoicedMidi: Double? = null
    private var demoActive = false
    private var demoTime = 0.0
    private var demoPhase = 0.0

    fun onPermissionResult(granted: Boolean) {
        if (granted) startMicrophone() else {
            _state.update { it.copy(statusText = "需要麦克风权限才能检测音高") }
        }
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
        demoActive = false
        demoTime = 0.0
        demoPhase = 0.0
        _state.update {
            it.copy(
                samples = emptyList(),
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

    fun playDemoPhrase() {
        newTake()
        PitchNative.create(SAMPLE_RATE.toFloat())
        demoActive = true
        demoTime = 0.0
        demoPhase = 0.0
        _state.update { it.copy(recording = true, paused = false, statusText = "正在生成示例唱段") }
        startDemoLoop()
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
        if (demoActive) {
            _state.update { it.copy(recording = true, paused = false, statusText = "正在生成示例唱段") }
            startDemoLoop()
            return
        }
        val audioRecord = recorder ?: return
        audioRecord.startRecording()
        _state.update { it.copy(recording = true, paused = false, statusText = "正在录音，曲线会跟着声音走") }
        startMicLoop(audioRecord)
    }

    private fun startDemoLoop() {
        captureJob = viewModelScope.launch(Dispatchers.Default) {
            while (isActive && demoTime < 4.2) {
                val block = FloatArray(BLOCK_SIZE) { index ->
                    val sampleTime = demoTime + index / SAMPLE_RATE.toDouble()
                    val hz = demoHz(sampleTime)
                    if (hz <= 0.0) {
                        0f
                    } else {
                        demoPhase += 2 * PI * hz / SAMPLE_RATE
                        (0.42 * sin(demoPhase)).toFloat()
                    }
                }
                consume(block)
                demoTime += BLOCK_SIZE / SAMPLE_RATE.toDouble()
                delay(20)
            }
            if (demoTime >= 4.2) {
                launch(Dispatchers.Main) { stopRecording() }
            }
        }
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
        val title = "练声 " + SimpleDateFormat("MM-dd HH:mm", Locale.CHINA).format(Date())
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

    fun open(take: SavedTake) {
        stopPlayback()
        stopCapture()
        audioFile = store.audioFile(take)
        _state.update {
            it.copy(
                samples = take.samples,
                elapsed = take.samples.lastOrNull()?.time ?: 0.0,
                playhead = 0.0,
                followLive = false,
                rangeText = rangeText(take.samples),
                statusText = "已打开 ${take.title}",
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
        PitchNative.create(SAMPLE_RATE.toFloat())
        recorder = audioRecord
        audioRecord.startRecording()
        demoActive = false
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
        demoActive = false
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
        val time = sampleCursor / SAMPLE_RATE.toDouble()
        _state.update { current ->
            val midi = if (reading.voiced) correctedMidi(PitchMath.midi(reading.frequencyHz)) else null
            val samples = current.samples + PitchSample(time, midi)
            if (midi != null) {
                current.copy(
                    samples = samples,
                    elapsed = time,
                    currentNote = PitchMath.noteName(midi),
                    currentHz = reading.frequencyHz,
                    currentCents = PitchMath.cents(midi),
                    rangeText = rangeText(samples),
                )
            } else {
                current.copy(samples = samples, elapsed = time, currentNote = "—", currentHz = 0f)
            }
        }
    }

    private fun demoHz(time: Double): Double {
        data class Note(val start: Double, val end: Double, val hz: Double, val vibrato: Boolean)
        val notes = listOf(
            Note(0.15, 0.95, 261.63, false),
            Note(1.05, 1.85, 329.63, false),
            Note(1.95, 2.75, 392.00, false),
            Note(2.85, 4.05, 523.25, true),
        )
        val note = notes.firstOrNull { time >= it.start && time < it.end } ?: return 0.0
        if (!note.vibrato) return note.hz
        val cents = 35.0 * sin(2 * PI * 5.2 * time)
        return note.hz * 2.0.pow(cents / 1200.0)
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

    override fun onCleared() {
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
