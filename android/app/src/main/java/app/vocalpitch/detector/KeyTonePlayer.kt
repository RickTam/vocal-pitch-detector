package app.vocalpitch.detector

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin

class KeyTonePlayer {
    private val lock = Any()
    private var track: AudioTrack? = null

    fun play(midi: Int, reference: Int) = synchronized(lock) {
        stopLocked()
        val clamped = midi.coerceIn(24, 96)
        val rate = 22_050
        val count = (rate * 0.42).toInt()
        val hz = reference * 2.0.pow((clamped - 69.0) / 12.0)
        val samples = ShortArray(count) { index ->
            val t = index / rate.toDouble()
            val attack = min(1.0, t * 80)
            val decay = exp(-t * 5.2)
            val fundamental = sin(2 * PI * hz * t)
            val overtone = 0.22 * sin(4 * PI * hz * t)
            (0.55 * attack * decay * (fundamental + overtone) * 32767).toInt().toShort()
        }
        val audioTrack = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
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
        audioTrack.write(samples, 0, samples.size)
        audioTrack.play()
        track = audioTrack
    }

    fun stop() = synchronized(lock) {
        stopLocked()
    }

    private fun stopLocked() {
        track?.run {
            try {
                stop()
            } catch (_: IllegalStateException) {
            }
            release()
        }
        track = null
    }
}
