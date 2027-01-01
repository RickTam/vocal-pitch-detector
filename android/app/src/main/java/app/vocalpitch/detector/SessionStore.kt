package app.vocalpitch.detector

import android.content.Context
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

class SessionStore(context: Context) {
    private val history = context.getSharedPreferences("take-history", Context.MODE_PRIVATE)
    private val directory = File(context.filesDir, "takes").apply { mkdirs() }

    fun audioFile(take: SavedTake): File = File(directory, take.audioFileName)

    fun newAudioFile(name: String): File = File(directory, name)

    fun load(): List<SavedTake> {
        val sorted = directory.listFiles { file -> file.extension == "json" }
            ?.mapNotNull { file ->
                runCatching { decode(JSONObject(file.readText())) }.getOrNull()
            }
            ?.sortedByDescending { it.createdAt }
            ?: emptyList()
        val previous = history.getStringSet("archived", emptySet()).orEmpty()
        val archived = archivedTakeIds(sorted, previous)
        if (previous != archived) history.edit().putStringSet("archived", archived).apply()
        return sorted.map { it.copy(archived = it.id in archived) }
    }

    fun save(take: SavedTake) {
        val data = encode(take).toString().toByteArray()
        val target = AtomicFile(File(directory, "${take.id}.json"))
        val stream = target.startWrite()
        try {
            stream.write(data)
            target.finishWrite(stream)
        } catch (error: Exception) {
            target.failWrite(stream)
            throw error
        }
    }

    fun delete(takes: List<SavedTake>) {
        val ids = takes.map { it.id }.toSet()
        val unused = takes.map { it.audioFileName }.toMutableSet()
        for (file in checkNotNull(directory.listFiles())) {
            if (file.extension != "json") continue
            val record = JSONObject(file.readText())
            if (record.getString("id") !in ids) unused.remove(record.getString("audioFileName"))
        }
        takes.forEach { check(File(directory, "${it.id}.json").delete()) }
        for (name in unused) {
            val file = File(directory, name)
            check(!file.exists() || file.delete())
        }
    }

    fun writeWav(samples: FloatArray, sampleRate: Int, file: File) {
        WavWriter(file, sampleRate).use { it.append(samples) }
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

internal class WavWriter(val file: File, private val sampleRate: Int) : java.io.Closeable {
    private val output = RandomAccessFile(file, "rw")
    private val pcm = ByteBuffer.allocate(8192).order(ByteOrder.LITTLE_ENDIAN)

    fun append(samples: FloatArray) {
        if (output.filePointer == 0L) output.seek(44)
        for (sample in samples) {
            pcm.putShort((sample.coerceIn(-1f, 1f) * 32767).toInt().toShort())
            if (!pcm.hasRemaining()) flush()
        }
    }

    private fun flush() {
        output.write(pcm.array(), 0, pcm.position())
        pcm.clear()
    }

    override fun close() {
        output.use {
            flush()
            val dataSize = (output.filePointer - 44).coerceAtLeast(0).toInt()
            output.seek(0)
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
        }
    }
}
