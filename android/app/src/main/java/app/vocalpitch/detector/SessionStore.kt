package app.vocalpitch.detector

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

class SessionStore(context: Context) {
    private val directory = File(context.filesDir, "takes").apply { mkdirs() }

    fun audioFile(take: SavedTake): File = File(directory, take.audioFileName)

    fun newAudioFile(name: String): File = File(directory, name)

    fun load(): List<SavedTake> {
        return directory.listFiles { file -> file.extension == "json" }
            ?.mapNotNull { file ->
                runCatching { decode(JSONObject(file.readText())) }.getOrNull()
            }
            ?.sortedByDescending { it.createdAt }
            ?: emptyList()
    }

    fun save(take: SavedTake) {
        File(directory, "${take.id}.json").writeText(encode(take).toString())
    }

    fun delete(takes: List<SavedTake>) {
        takes.forEach { take ->
            File(directory, "${take.id}.json").delete()
            audioFile(take).delete()
        }
    }

    fun writeWav(samples: FloatArray, sampleRate: Int, file: File) {
        val dataSize = samples.size * 2
        FileOutputStream(file).use { output ->
            val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
            header.put("RIFF".toByteArray())
            header.putInt(36 + dataSize)
            header.put("WAVE".toByteArray())
            header.put("fmt ".toByteArray())
            header.putInt(16)
            header.putShort(1)
            header.putShort(1)
            header.putInt(sampleRate)
            header.putInt(sampleRate * 2)
            header.putShort(2)
            header.putShort(16)
            header.put("data".toByteArray())
            header.putInt(dataSize)
            output.write(header.array())
            val pcm = ByteBuffer.allocate(dataSize).order(ByteOrder.LITTLE_ENDIAN)
            samples.forEach { sample ->
                val clipped = sample.coerceIn(-1f, 1f)
                pcm.putShort((clipped * 32767).toInt().toShort())
            }
            output.write(pcm.array())
        }
    }

    private fun encode(take: SavedTake): JSONObject {
        val samples = JSONArray()
        take.samples.forEach { sample ->
            samples.put(
                JSONObject()
                    .put("time", sample.time)
                    .put("midi", sample.midi ?: JSONObject.NULL),
            )
        }
        return JSONObject()
            .put("id", take.id)
            .put("title", take.title)
            .put("createdAt", take.createdAt)
            .put("audioFileName", take.audioFileName)
            .put("samples", samples)
    }

    private fun decode(json: JSONObject): SavedTake {
        val samplesJson = json.getJSONArray("samples")
        val samples = buildList {
            for (index in 0 until samplesJson.length()) {
                val item = samplesJson.getJSONObject(index)
                val midi = if (item.isNull("midi")) null else item.getDouble("midi")
                add(PitchSample(item.getDouble("time"), midi))
            }
        }
        return SavedTake(
            id = json.getString("id"),
            title = json.getString("title"),
            createdAt = json.getLong("createdAt"),
            samples = samples,
            audioFileName = json.getString("audioFileName"),
        )
    }
}
