package app.vocalpitch.detector

import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

data class DecodedAudio(
    val samples: FloatArray,
    val sampleRate: Int,
)

object AudioFileDecoder {
    fun decode(context: Context, uri: Uri): DecodedAudio {
        context.contentResolver.openInputStream(uri)?.use { input ->
            val header = ByteArray(12)
            if (input.read(header) == 12 && String(header, 0, 4) == "RIFF" && String(header, 8, 4) == "WAVE") {
                return decodeWav(context, uri)
            }
        }
        return decodeCompressed(context, uri)
    }

    fun copyTo(context: Context, uri: Uri, destination: File) {
        context.contentResolver.openInputStream(uri)?.use { input ->
            destination.outputStream().use { output -> input.copyTo(output) }
        }
    }

    private fun decodeWav(context: Context, uri: Uri): DecodedAudio {
        val bytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: error("Unreadable input")
        val buffer = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        buffer.position(22)
        val channels = buffer.short.toInt().coerceAtLeast(1)
        val sampleRate = buffer.int
        buffer.position(34)
        val bits = buffer.short.toInt()
        var offset = 12
        var dataSize = 0
        while (offset + 8 <= bytes.size) {
            val chunk = String(bytes, offset, 4)
            val size = ByteBuffer.wrap(bytes, offset + 4, 4).order(ByteOrder.LITTLE_ENDIAN).int
            if (chunk == "data") {
                offset += 8
                dataSize = size
                break
            }
            offset += 8 + size
        }
        if (dataSize <= 0 || bits != 16) error("Unsupported WAV encoding")
        val frames = dataSize / (2 * channels)
        val samples = FloatArray(frames)
        val pcm = ByteBuffer.wrap(bytes, offset, dataSize).order(ByteOrder.LITTLE_ENDIAN)
        for (frame in 0 until frames) {
            var sum = 0f
            repeat(channels) {
                sum += pcm.short / 32768f
            }
            samples[frame] = sum / channels
        }
        return DecodedAudio(samples, sampleRate)
    }

    private fun decodeCompressed(context: Context, uri: Uri): DecodedAudio {
        val extractor = MediaExtractor()
        extractor.setDataSource(context, uri, null)
        val track = (0 until extractor.trackCount).firstOrNull { index ->
            extractor.getTrackFormat(index).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
        } ?: error("No audio track")
        extractor.selectTrack(track)
        val format = extractor.getTrackFormat(track)
        val mime = format.getString(MediaFormat.KEY_MIME) ?: error("Missing audio MIME type")
        val codec = MediaCodec.createDecoderByType(mime)
        codec.configure(format, null, null, 0)
        codec.start()
        val sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        val channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT).coerceAtLeast(1)
        val pcm = ArrayList<Float>()
        val info = MediaCodec.BufferInfo()
        var inputDone = false
        var outputDone = false
        while (!outputDone) {
            if (!inputDone) {
                val inputIndex = codec.dequeueInputBuffer(10_000)
                if (inputIndex >= 0) {
                    val input = codec.getInputBuffer(inputIndex) ?: continue
                    val size = extractor.readSampleData(input, 0)
                    if (size < 0) {
                        codec.queueInputBuffer(inputIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputDone = true
                    } else {
                        codec.queueInputBuffer(inputIndex, 0, size, extractor.sampleTime, 0)
                        extractor.advance()
                    }
                }
            }
            val outputIndex = codec.dequeueOutputBuffer(info, 10_000)
            if (outputIndex >= 0) {
                val output = codec.getOutputBuffer(outputIndex)
                if (output != null && info.size > 0) {
                    output.position(info.offset)
                    output.limit(info.offset + info.size)
                    val shorts = output.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                    val frames = shorts.remaining() / channels
                    repeat(frames) {
                        var sum = 0f
                        repeat(channels) { sum += shorts.get() / 32768f }
                        pcm.add(sum / channels)
                    }
                }
                codec.releaseOutputBuffer(outputIndex, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outputDone = true
            }
        }
        codec.stop()
        codec.release()
        extractor.release()
        return DecodedAudio(pcm.toFloatArray(), sampleRate)
    }
}
