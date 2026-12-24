package app.vocalpitch.detector

object CurveFilter {
    fun apply(samples: List<PitchSample>): List<PitchSample> {
        if (samples.size <= 2) return samples
        var midi = samples.map { it.midi }
        midi = foldOctaves(midi)
        midi = median(midi)
        midi = flattenShortExcursions(midi)
        midi = dropShortIslands(midi, 3)
        return samples.mapIndexed { index, sample -> sample.copy(midi = midi[index]) }
    }

    private fun foldOctaves(midi: List<Double?>): List<Double?> {
        val result = midi.toMutableList()
        for (index in result.indices) {
            val value = result[index] ?: continue
            val neighbors = ((index - 4).coerceAtLeast(0)..(index + 4).coerceAtMost(result.lastIndex))
                .filter { it != index }
                .mapNotNull { result[it] }
                .sorted()
            if (neighbors.size < 2) continue
            val anchor = neighbors[neighbors.size / 2]
            var folded = value
            while (folded - anchor > 6.5) folded -= 12
            while (anchor - folded > 6.5) folded += 12
            result[index] = folded
        }
        return result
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
            while (end < result.size && result[end] != null && kotlin.math.abs(result[end]!! - previous) > 1.6 && end - index < 8) {
                end += 1
            }
            val next = result.getOrNull(end)
            if (end - index <= 8 && next != null && kotlin.math.abs(next - previous) < 1.2) {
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
