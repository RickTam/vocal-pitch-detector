package app.vocalpitch.detector

import kotlin.math.log2
import kotlin.math.pow
import kotlin.math.roundToInt

data class PitchSample(
    val time: Double,
    val midi: Double?,
)

data class SavedTake(
    val id: String,
    val title: String,
    val createdAt: Long,
    val samples: List<PitchSample>,
    val audioFileName: String,
    val archived: Boolean = false,
)

object PitchMath {
    private val noteNames = arrayOf("C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B")

    fun midi(fromHz: Float): Double = 69.0 + 12.0 * log2(fromHz / 440.0)

    fun noteName(midi: Double): String {
        val nearest = midi.roundToInt()
        val index = ((nearest % 12) + 12) % 12
        val octave = nearest / 12 - 1
        return "${noteNames[index]}$octave"
    }

    fun isBlackKey(midi: Int): Boolean = ((midi % 12) + 12) % 12 in setOf(1, 3, 6, 8, 10)

    fun cents(midi: Double): Double = (midi - midi.roundToInt()) * 100.0
}

enum class KeyboardSize(val title: Int, val widthDp: Int) {
    Small(R.string.small, 36),
    Medium(R.string.medium, 46),
    Large(R.string.large, 60),
    ;

    companion object {
        const val ReferenceSemitones = 24.0

        fun deviceScale(screenWidthDp: Float): Float {
            val ratio = (screenWidthDp / 402f).toDouble()
            return ratio.pow(0.62).toFloat().coerceIn(0.92f, 1.9f)
        }

        fun scaledWidthDp(baseDp: Int, semitonesVisible: Double, screenWidthDp: Float): Float {
            val span = semitonesVisible.coerceIn(8.0, 48.0)
            val zoom = (ReferenceSemitones / span).toFloat()
            val device = deviceScale(screenWidthDp)
            return (baseDp * zoom * device).coerceIn(28f, 88f * device)
        }
    }
}

// Stored curves always use A440; only the working copy uses the user's reference.
internal fun tuningOffset(reference: Int) = 12 * log2(440.0 / reference)
internal fun List<PitchSample>.shifted(delta: Double) =
    if (delta == 0.0) this else map { it.copy(midi = it.midi?.plus(delta)) }

internal fun List<PitchSample>.times() = DoubleArray(size) { get(it).time }
internal fun List<PitchSample>.pitches() = DoubleArray(size) { get(it).midi ?: Double.NaN }
