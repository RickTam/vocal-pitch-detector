package app.vocalpitch.detector

import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertEquals
import org.junit.Test

class RecordingTest {
    @Test
    fun referenceChangeKeepsOriginalFrequencyAndSilence() {
        val original = listOf(PitchSample(0.0, PitchMath.midi(442f)), PitchSample(0.02, null))
        val calibrated = original.shifted(tuningOffset(442))
        assertEquals(69.0, calibrated.first().midi!!, 0.00001)
        assertEquals(original, calibrated.shifted(-tuningOffset(442)))
    }

    @Test
    fun filterRetainsRealOctavesInBothDirections() {
        val notes = List(60) { PitchSample(it * 0.02, if (it in 20..39) 69.0 else 57.0) }
        assertEquals(notes, CurveFilter.apply(notes))
    }

    @Test
    fun freeHistoryHidesOnlyDisplacedRecordings() {
        val all = (4 downTo 1).map { SavedTake("$it", "take", it.toLong(), emptyList(), "$it.wav") }
        assertEquals(emptySet<String>(), archivedTakeIds(all.drop(1), emptySet()))
        val archived = archivedTakeIds(all, emptySet())
        assertEquals(setOf("1"), archived)
        assertEquals(archived, archivedTakeIds(all.drop(1), archived))
        assertEquals(4, all.size)
    }

    @Test
    fun wavFlushesPartialBlocksAndPatchesHeader() {
        val file = File.createTempFile("take", ".wav")
        try {
            WavWriter(file, 48000).use { writer ->
                writer.append(FloatArray(4095) { -1f })
                writer.append(floatArrayOf(0f, 1.2f))
            }
            val data = ByteBuffer.wrap(file.readBytes()).order(ByteOrder.LITTLE_ENDIAN)
            assertEquals(44 + 4097 * 2, data.capacity())
            assertEquals(data.capacity() - 8, data.getInt(4))
            assertEquals(48000, data.getInt(24))
            assertEquals(4097 * 2, data.getInt(40))
            assertEquals(-32767, data.getShort(44).toInt())
            assertEquals(0, data.getShort(data.capacity() - 4).toInt())
            assertEquals(32767, data.getShort(data.capacity() - 2).toInt())
        } finally {
            file.delete()
        }
    }

    @Test
    fun liveFilterPreservesOldSnapshotsAndCorrectsOctaveSpikes() {
        val raw = LiveCurve()
        val filtered = LiveCurve()
        var previous: List<PitchSample> = emptyList()
        repeat(500) { index ->
            raw.append(PitchSample(index * 0.02, if (index % 100 == 50) 81.0 else 69.0))
            val snapshot = filtered.filter(raw.snapshot())
            assertEquals(index + 1, snapshot.size)
            if (index == 60) previous = snapshot
        }
        assertEquals(61, previous.size)
        assertEquals(69.0, previous[50].midi!!, 0.001)
        assertEquals(CurveFilter.apply(raw.snapshot()), filtered.filter(raw.snapshot()))
    }
}
