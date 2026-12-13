package com.adilhanney.saber

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteOrder
import java.util.concurrent.Executors

/**
 * Decodes a recording (e.g. AAC in .m4a) to raw 16-bit little-endian PCM
 * for on-device transcription (lib/data/audio/audio_decoding.dart),
 * with the platform's MediaCodec. Runs off the main thread.
 */
object AudioDecoder {
    private const val CHANNEL = "com.adilhanney.saber/audio_decoder"
    private const val TIMEOUT_US = 10_000L

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "decodeToPcm") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val input = call.argument<String>("input")
                val output = call.argument<String>("output")
                if (input == null || output == null) {
                    result.error("bad_args", "input and output are required", null)
                    return@setMethodCallHandler
                }
                executor.execute {
                    try {
                        val format = decode(input, output)
                        mainHandler.post { result.success(format) }
                    } catch (e: Exception) {
                        File(output).delete()
                        mainHandler.post { result.error("decode_failed", e.toString(), null) }
                    }
                }
            }
    }

    /** Returns the PCM's sampleRate and channels. */
    private fun decode(input: String, output: String): Map<String, Int> {
        // MediaCodec's PCM is in native order: little-endian on every
        // Android ABI, as the Dart side expects.
        check(ByteOrder.nativeOrder() == ByteOrder.LITTLE_ENDIAN)
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(input)
            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)
                    ?.startsWith("audio/") == true
            } ?: throw IllegalArgumentException("No audio track in $input")
            extractor.selectTrack(track)
            val inputFormat = extractor.getTrackFormat(track)
            var sampleRate = inputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = inputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)

            codec = MediaCodec.createDecoderByType(
                inputFormat.getString(MediaFormat.KEY_MIME)!!
            )
            codec.configure(inputFormat, null, null, 0)
            codec.start()

            BufferedOutputStream(FileOutputStream(output)).use { out ->
                val info = MediaCodec.BufferInfo()
                var inputDone = false
                var outputDone = false
                var chunk = ByteArray(0)
                while (!outputDone) {
                    if (!inputDone) {
                        val index = codec.dequeueInputBuffer(TIMEOUT_US)
                        if (index >= 0) {
                            val buffer = codec.getInputBuffer(index)!!
                            val size = extractor.readSampleData(buffer, 0)
                            if (size < 0) {
                                codec.queueInputBuffer(
                                    index, 0, 0, 0,
                                    MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                                )
                                inputDone = true
                            } else {
                                codec.queueInputBuffer(
                                    index, 0, size, extractor.sampleTime, 0,
                                )
                                extractor.advance()
                            }
                        }
                    }

                    val index = codec.dequeueOutputBuffer(info, TIMEOUT_US)
                    if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val format = codec.outputFormat
                        sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        if (format.containsKey(MediaFormat.KEY_PCM_ENCODING) &&
                            format.getInteger(MediaFormat.KEY_PCM_ENCODING) !=
                            android.media.AudioFormat.ENCODING_PCM_16BIT
                        ) {
                            throw IllegalStateException("Decoder output isn't 16-bit PCM")
                        }
                    } else if (index >= 0) {
                        if (info.size > 0) {
                            val buffer = codec.getOutputBuffer(index)!!
                            buffer.position(info.offset)
                            buffer.limit(info.offset + info.size)
                            if (chunk.size < info.size) chunk = ByteArray(info.size)
                            buffer.get(chunk, 0, info.size)
                            out.write(chunk, 0, info.size)
                        }
                        codec.releaseOutputBuffer(index, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                            outputDone = true
                        }
                    }
                }
            }
            return mapOf("sampleRate" to sampleRate, "channels" to channels)
        } finally {
            try {
                codec?.stop()
            } catch (_: IllegalStateException) {
            }
            codec?.release()
            extractor.release()
        }
    }
}
