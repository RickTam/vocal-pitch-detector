package app.vocalpitch.detector

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.sin

class Metronome(private val scope: CoroutineScope) {
    private var job: Job? = null
    var onBeat: ((Int, Boolean) -> Unit)? = null

    fun start(bpm: Double, beatsPerBar: Int) {
        stop()
        val interval = (60_000.0 / bpm.coerceAtLeast(40.0)).toLong()
        job = scope.launch {
            var beat = 0
            while (isActive) {
                val accent = beat % beatsPerBar.coerceAtLeast(1) == 0
                playClick(accent)
                onBeat?.invoke(beat, accent)
                beat += 1
                delay(interval)
            }
        }
    }

    fun stop() {
        job?.cancel()
        job = null
    }

    private fun playClick(accent: Boolean) {
        val rate = 22_050
        val count = (rate * 0.045).toInt()
        val hz = if (accent) 1_320.0 else 880.0
        val samples = ShortArray(count) { index ->
            val t = index / rate.toDouble()
            val envelope = exp(-t * 48)
            (envelope * sin(2 * PI * hz * t) * 0.7 * 32767).toInt().toShort()
        }
        val track = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setSampleRate(rate)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build(),
            )
            .setBufferSizeInBytes(samples.size * 2)
            .setTransferMode(AudioTrack.MODE_STATIC)
            .build()
        track.write(samples, 0, samples.size)
        track.play()
        scope.launch {
            delay(80)
            track.release()
        }
    }
}
