package com.arcform.arcform_ai

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Rect
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors

/**
 * Encodes a sequence of composited HUD PNG frames into a shareable H.264 MP4
 * highlight clip using Android's built-in MediaCodec + MediaMuxer APIs, and
 * optionally muxes the trimmed original audio track from [sourceVideoPath].
 */
class VideoHighlightExporter(private val context: Context) : MethodChannel.MethodCallHandler {

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    companion object {
        private const val CHANNEL = "com.arcform.shotcoach/video_exporter"
        private const val MIME_TYPE = "video/avc"
        private const val BIT_RATE = 3_500_000
        private const val I_FRAME_INTERVAL = 1
        private const val TIMEOUT_US = 10_000L

        fun register(context: Context, messenger: BinaryMessenger) {
            val channel = MethodChannel(messenger, CHANNEL)
            channel.setMethodCallHandler(VideoHighlightExporter(context.applicationContext))
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "encodeMp4") {
            result.notImplemented()
            return
        }

        val framePaths = (call.argument<List<Any>>("framePaths") ?: emptyList())
            .mapNotNull { it as? String }
        val repeatCounts = (call.argument<List<Any>>("repeatCounts") ?: emptyList())
            .mapNotNull { (it as? Number)?.toInt() }
        val outputPath = call.argument<String>("outputPath")
        val width = (call.argument<Int>("width") ?: 544).let { if (it % 2 == 0) it else it - 1 }
        val height = (call.argument<Int>("height") ?: 960).let { if (it % 2 == 0) it else it - 1 }
        val fps = (call.argument<Int>("fps") ?: 10).coerceIn(4, 30)
        val sourceVideoPath = call.argument<String>("sourceVideoPath")
        val audioStartMs = (call.argument<Number>("audioStartMs")?.toLong() ?: 0L).coerceAtLeast(0L)

        if (framePaths.isEmpty() || outputPath.isNullOrBlank()) {
            result.error("INVALID_ARGS", "Missing framePaths or outputPath.", null)
            return
        }

        executor.execute {
            try {
                encode(
                    framePaths = framePaths,
                    repeatCounts = repeatCounts,
                    outputPath = outputPath,
                    width = width,
                    height = height,
                    fps = fps,
                    sourceVideoPath = sourceVideoPath,
                    audioStartMs = audioStartMs,
                )
                mainHandler.post { result.success(outputPath) }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error("ENCODE_FAILED", e.message ?: "MP4 encoding failed.", null)
                }
            }
        }
    }

    private fun encode(
        framePaths: List<String>,
        repeatCounts: List<Int>,
        outputPath: String,
        width: Int,
        height: Int,
        fps: Int,
        sourceVideoPath: String?,
        audioStartMs: Long,
    ) {
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()
        if (outFile.exists()) outFile.delete()

        // Prepare optional original audio extractor BEFORE muxer.start().
        var audioExtractor: MediaExtractor? = null
        var audioFormat: MediaFormat? = null
        if (!sourceVideoPath.isNullOrBlank() && File(sourceVideoPath).exists()) {
            try {
                val extractor = MediaExtractor()
                extractor.setDataSource(sourceVideoPath)
                for (i in 0 until extractor.trackCount) {
                    val fmt = extractor.getTrackFormat(i)
                    val mime = fmt.getString(MediaFormat.KEY_MIME) ?: continue
                    if (mime.startsWith("audio/")) {
                        extractor.selectTrack(i)
                        audioExtractor = extractor
                        audioFormat = fmt
                        break
                    }
                }
                if (audioExtractor == null) {
                    extractor.release()
                }
            } catch (_: Exception) {
                try {
                    audioExtractor?.release()
                } catch (_: Exception) {
                }
                audioExtractor = null
                audioFormat = null
            }
        }

        val format = MediaFormat.createVideoFormat(MIME_TYPE, width, height).apply {
            setInteger(
                MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface,
            )
            setInteger(MediaFormat.KEY_BIT_RATE, BIT_RATE)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, I_FRAME_INTERVAL)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0)
            }
        }

        val codec = MediaCodec.createEncoderByType(MIME_TYPE)
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        val inputSurface = codec.createInputSurface()
        codec.start()

        val muxer = MediaMuxer(outFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        val bufferInfo = MediaCodec.BufferInfo()
        val frameDurationUs = 1_000_000L / fps.toLong()
        var videoTrackIndex = -1
        var audioTrackIndex = -1
        var muxerStarted = false
        var encodedFrameCount = 0L

        fun drainEncoder(endOfStream: Boolean) {
            if (endOfStream) {
                codec.signalEndOfInputStream()
            }
            while (true) {
                val outputIndex = codec.dequeueOutputBuffer(bufferInfo, TIMEOUT_US)
                when {
                    outputIndex == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                        if (!endOfStream) return
                    }

                    outputIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        if (muxerStarted) {
                            throw IllegalStateException("MediaCodec output format changed twice.")
                        }
                        videoTrackIndex = muxer.addTrack(codec.outputFormat)
                        val fmt = audioFormat
                        if (audioExtractor != null && fmt != null) {
                            try {
                                audioTrackIndex = muxer.addTrack(fmt)
                            } catch (_: Exception) {
                                audioTrackIndex = -1
                                try {
                                    audioExtractor?.release()
                                } catch (_: Exception) {
                                }
                                audioExtractor = null
                            }
                        }
                        muxer.start()
                        muxerStarted = true
                    }

                    outputIndex >= 0 -> {
                        val encodedData = codec.getOutputBuffer(outputIndex)
                            ?: throw IllegalStateException("Encoder output buffer was null.")
                        if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) {
                            bufferInfo.size = 0
                        }
                        if (bufferInfo.size > 0 && muxerStarted) {
                            encodedData.position(bufferInfo.offset)
                            encodedData.limit(bufferInfo.offset + bufferInfo.size)
                            bufferInfo.presentationTimeUs = encodedFrameCount * frameDurationUs
                            encodedFrameCount++
                            muxer.writeSampleData(videoTrackIndex, encodedData, bufferInfo)
                        }
                        codec.releaseOutputBuffer(outputIndex, false)
                        if ((bufferInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
                            return
                        }
                    }
                }
            }
        }

        val dstRect = Rect(0, 0, width, height)
        try {
            framePaths.forEachIndexed { i, path ->
                val file = File(path)
                if (!file.exists()) return@forEachIndexed
                val bitmap: Bitmap = BitmapFactory.decodeFile(file.absolutePath) ?: return@forEachIndexed
                val repeats = repeatCounts.getOrNull(i)?.coerceIn(1, 30) ?: 1
                try {
                    repeat(repeats) {
                        val canvas = inputSurface.lockCanvas(null)
                        try {
                            canvas.drawColor(Color.BLACK)
                            canvas.drawBitmap(bitmap, null, dstRect, null)
                        } finally {
                            inputSurface.unlockCanvasAndPost(canvas)
                        }
                        drainEncoder(endOfStream = false)
                    }
                } finally {
                    bitmap.recycle()
                }
            }
            drainEncoder(endOfStream = true)

            // Copy trimmed original audio samples into the muxed MP4 if available.
            val extractor = audioExtractor
            val fmt = audioFormat
            if (muxerStarted && audioTrackIndex >= 0 && extractor != null && fmt != null) {
                try {
                    val totalVideoUs = encodedFrameCount * frameDurationUs
                    val maxSize = if (fmt.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                        fmt.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE).coerceAtLeast(256 * 1024)
                    } else {
                        256 * 1024
                    }
                    val audioBuf = ByteBuffer.allocate(maxSize)
                    val audioInfo = MediaCodec.BufferInfo()
                    extractor.seekTo(audioStartMs * 1000L, MediaExtractor.SEEK_TO_CLOSEST_SYNC)

                    var firstPtsUs = -1L
                    var lastWrittenPtsUs = -1L
                    while (true) {
                        audioBuf.clear()
                        val sampleSize = extractor.readSampleData(audioBuf, 0)
                        if (sampleSize < 0) break
                        val sampleTime = extractor.sampleTime
                        if (sampleTime < 0) break
                        if (firstPtsUs < 0) firstPtsUs = sampleTime
                        var rebasedPts = sampleTime - firstPtsUs
                        if (rebasedPts >= totalVideoUs) break
                        if (lastWrittenPtsUs >= 0 && rebasedPts <= lastWrittenPtsUs) {
                            rebasedPts = lastWrittenPtsUs + 1L
                        }
                        val flags = if ((extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) {
                            MediaCodec.BUFFER_FLAG_KEY_FRAME
                        } else {
                            0
                        }
                        audioInfo.set(0, sampleSize, rebasedPts, flags)
                        audioBuf.position(0)
                        audioBuf.limit(sampleSize)
                        muxer.writeSampleData(audioTrackIndex, audioBuf, audioInfo)
                        lastWrittenPtsUs = rebasedPts
                        extractor.advance()
                    }
                } catch (_: Exception) {
                    // Best-effort audio copy; keep video-only output intact on error.
                }
            }
        } finally {
            try {
                audioExtractor?.release()
            } catch (_: Exception) {
            }
            try {
                codec.stop()
            } catch (_: Exception) {
            }
            try {
                codec.release()
            } catch (_: Exception) {
            }
            try {
                inputSurface.release()
            } catch (_: Exception) {
            }
            try {
                if (muxerStarted) {
                    muxer.stop()
                }
            } catch (_: Exception) {
            }
            try {
                muxer.release()
            } catch (_: Exception) {
            }
        }
    }
}
