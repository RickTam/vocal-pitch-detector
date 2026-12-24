package app.vocalpitch.detector

import org.json.JSONArray
import org.json.JSONObject

enum class KeyboardSize(val title: String, val widthDp: Int) {
    Small("小", 36),
    Medium("中", 46),
    Large("大", 60),
    ;

    companion object {
        const val ReferenceSemitones = 24.0

        fun scaledWidthDp(baseDp: Int, semitonesVisible: Double): Float {
            val span = semitonesVisible.coerceIn(8.0, 48.0)
            val scale = (ReferenceSemitones / span).toFloat()
            return (baseDp * scale).coerceIn(28f, 88f)
        }
    }
}

enum class PracticePattern(val title: String, val degrees: List<Int>) {
    Turn("12321", listOf(0, 2, 4, 2, 0)),
    Scale("123454321", listOf(0, 2, 4, 5, 7, 5, 4, 2, 0)),
    Arpeggio("13531", listOf(0, 4, 7, 4, 0)),
}

enum class PracticeDirection(val title: String) {
    Up("上行"),
    Down("下行"),
    Both("上下行"),
}

enum class SequenceShift(val title: String) {
    None("不模进"),
    Up("半音上行"),
    Down("半音下行"),
}

data class GuideNote(
    val start: Double,
    val duration: Double,
    val midi: Int,
)

object PracticeGuide {
    fun notes(
        startMidi: Int,
        pattern: PracticePattern,
        direction: PracticeDirection,
        shift: SequenceShift,
        repeats: Int,
        bpm: Double,
    ): List<GuideNote> {
        val beat = 60.0 / bpm.coerceAtLeast(40.0)
        var cursor = 0.35
        val notes = mutableListOf<GuideNote>()
        repeat(repeats.coerceAtLeast(1)) { step ->
            val offset = when (shift) {
                SequenceShift.None -> 0
                SequenceShift.Up -> step
                SequenceShift.Down -> -step
            }
            val root = (startMidi + offset).coerceIn(36, 84)
            sequence(root, pattern, direction).forEach { midi ->
                notes += GuideNote(cursor, beat * 0.86, midi)
                cursor += beat
            }
            cursor += beat * 0.5
        }
        return notes
    }

    fun notes(songJson: String, bpm: Double): List<GuideNote> {
        val song = JSONObject(songJson)
        val items = song.getJSONArray("notes")
        val beat = 60.0 / bpm.coerceAtLeast(40.0)
        var cursor = 0.35
        return buildList {
            for (index in 0 until items.length()) {
                val item = items.getJSONObject(index)
                val duration = item.optDouble("beats", 1.0).coerceAtLeast(0.2) * beat
                add(GuideNote(cursor, duration * 0.9, item.getInt("midi").coerceIn(24, 96)))
                cursor += duration
            }
        }
    }

    fun songJson(notes: List<GuideNote>, bpm: Double, title: String): String {
        val beat = 60.0 / bpm.coerceAtLeast(40.0)
        val array = JSONArray()
        notes.forEach { note ->
            array.put(
                JSONObject()
                    .put("midi", note.midi)
                    .put("beats", ((note.duration / beat) * 4).toInt().coerceAtLeast(1) / 4.0),
            )
        }
        return JSONObject().put("title", title).put("notes", array).toString()
    }

    private fun sequence(root: Int, pattern: PracticePattern, direction: PracticeDirection): List<Int> {
        val up = pattern.degrees.map { root + it }
        return when (direction) {
            PracticeDirection.Up -> up
            PracticeDirection.Down -> up.reversed()
            PracticeDirection.Both -> up + up.dropLast(1).reversed()
        }
    }
}
