package app.vocalpitch.detector

object CurveFilter {
    fun apply(samples: List<PitchSample>): List<PitchSample> {
        if (samples.size <= 2) return samples
        var midi = samples.map { it.midi }
        midi = median(midi)
        midi = flattenShortExcursions(midi)
        midi = dropShortIslands(midi, 3)
        return samples.mapIndexed { index, sample -> sample.copy(midi = midi[index]) }
    }

    private fun flattenShortExcursions(midi: List<Double?>): List<Double?> {
        val result = midi.toMutableList()
        var index = 1
        while (index < result.lastIndex) {
            val previous = result[index - 1]
            val current = result[index]
            if (previous == null || current == null || kotlin.math.abs(current - previous) <= 1.6) {
                index += 1
                continue
            }
            var end = index
            while (end < result.size && result[end] != null && kotlin.math.abs(result[end]!! - previous) > 1.6 && end - index < 3) {
                end += 1
            }
            val next = result.getOrNull(end)
            if (end - index <= 3 && next != null && kotlin.math.abs(next - previous) < 1.2) {
                for (cursor in index until end) result[cursor] = (previous + next) / 2
                index = end
            } else {
                index += 1
            }
        }
        return result
    }

    private fun median(midi: List<Double?>): List<Double?> {
        return midi.indices.map { index ->
            if (midi[index] == null) return@map null
            val window = midi.subList(maxOf(0, index - 2), minOf(midi.size, index + 3)).filterNotNull().sorted()
            if (window.size < 3) midi[index] else window[window.size / 2]
        }
    }

    private fun dropShortIslands(midi: List<Double?>, minimum: Int): List<Double?> {
        val result = midi.toMutableList()
        var index = 0
        while (index < result.size) {
            if (result[index] == null) {
                index += 1
                continue
            }
            var end = index
            while (end < result.size && result[end] != null) end += 1
            if (end - index < minimum) {
                for (cursor in index until end) result[cursor] = null
            }
            index = end
        }
        return result
    }
}

// Published snapshots share an append-only prefix. Later frames never change an
// existing snapshot, including the provisional tail used for live filtering.
internal class LiveCurve {
    private val prefix = java.util.Collections.synchronizedList(ArrayList<PitchSample>())
    private var low = Double.POSITIVE_INFINITY
    private var high = Double.NEGATIVE_INFINITY
    private var last: Double? = null

    fun append(sample: PitchSample) {
        prefix.add(sample)
        sample.midi?.let {
            low = minOf(low, it)
            high = maxOf(high, it)
            last = it
        }
    }

    fun snapshot(tail: List<PitchSample> = emptyList()): Snapshot =
        Snapshot(prefix, prefix.size, tail, low, high, last)

    fun filter(raw: List<PitchSample>): Snapshot {
        // Keep context on both sides for median filtering and short excursions.
        val start = maxOf(0, prefix.size - 32)
        val window = CurveFilter.apply(raw.subList(start, raw.size))
        while (prefix.size < raw.size - 24) append(window[prefix.size - start])
        return snapshot(window.drop(prefix.size - start))
    }

    class Snapshot(
        private val prefix: List<PitchSample>,
        private val count: Int,
        private val tail: List<PitchSample>,
        low: Double, high: Double, last: Double?,
    ) : AbstractList<PitchSample>() {
        override val size = count + tail.size
        override fun get(index: Int) = if (index < count) prefix[index] else tail[index - count]
        private val voiced = tail.mapNotNull { it.midi }
        val latest = voiced.lastOrNull() ?: last
        val range = if (latest == null) "—" else {
            val min = minOf(low, voiced.minOrNull() ?: low)
            val max = maxOf(high, voiced.maxOrNull() ?: high)
            "${PitchMath.noteName(min)} – ${PitchMath.noteName(max)}"
        }
    }
}
