package app.vocalpitch.detector

import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.PI
import kotlin.math.sin

data class PitchUiState(
    val listening: Boolean = false,
    val permissionDenied: Boolean = false,
    val statusText: String = "点按开始，对准麦克风发声",
    val voiced: Boolean = false,
    val noteName: String = "—",
    val frequencyHz: Float = 0f,
    val cents: Float = 0f,
)

class PitchViewModel : ViewModel() {
    private val _state = MutableStateFlow(PitchUiState())
    val state: StateFlow<PitchUiState> = _state

    private var captureJob: Job? = null
    private var recorder: AudioRecord? = null

    fun onPermissionResult(granted: Boolean) {
        if (granted) {
            startMicrophone()
        } else {
            _state.update {
                it.copy(permissionDenied = true, statusText = "需要麦克风权限才能检测音高")
            }
        }
    }

    fun toggleListening() {
        if (_state.value.listening) {
            stop()
        } else {
            startMicrophone()
        }
    }

    fun playDemoTone() {
        stop()
        PitchNative.create(SAMPLE_RATE.toFloat())
        _state.update { it.copy(listening = true, statusText = "正在播放 A4 试音") }
        captureJob = viewModelScope.launch(Dispatchers.Default) {
            var phase = 0.0
            val block = FloatArray(BLOCK_SIZE)
            while (isActive) {
                for (i in block.indices) {
                    block[i] = (0.4 * sin(phase)).toFloat()
                    phase += 2.0 * PI * DEMO_HZ / SAMPLE_RATE
                    if (phase > 2.0 * PI) {
                        phase -= 2.0 * PI
                    }
                }
                publish(PitchNative.process(block))
                kotlinx.coroutines.delay(40)
            }
        }
    }

    fun stop() {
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
        _state.update {
            it.copy(
                listening = false,
                voiced = false,
                noteName = "—",
                frequencyHz = 0f,
                cents = 0f,
                statusText = "已停止",
            )
        }
    }

    private fun startMicrophone() {
        stop()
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
        _state.update { it.copy(listening = true, permissionDenied = false, statusText = "正在听音") }

        captureJob = viewModelScope.launch(Dispatchers.Default) {
            val buffer = FloatArray(BLOCK_SIZE)
            while (isActive) {
                val read = audioRecord.read(buffer, 0, buffer.size, AudioRecord.READ_BLOCKING)
                if (read > 0) {
                    val slice = if (read == buffer.size) buffer else buffer.copyOf(read)
                    publish(PitchNative.process(slice))
                }
            }
        }
    }

    private fun publish(reading: PitchReading?) {
        if (reading == null) {
            return
        }
        _state.update { current ->
            if (reading.voiced) {
                current.copy(
                    voiced = true,
                    noteName = reading.noteName.ifBlank { "—" },
                    frequencyHz = reading.frequencyHz,
                    cents = reading.cents,
                    statusText = "已检测到音高",
                )
            } else {
                current.copy(voiced = false)
            }
        }
    }

    override fun onCleared() {
        stop()
        PitchNative.destroy()
        super.onCleared()
    }

    companion object {
        private const val SAMPLE_RATE = 48_000
        private const val BLOCK_SIZE = 1024
        private const val DEMO_HZ = 440.0
    }
}
