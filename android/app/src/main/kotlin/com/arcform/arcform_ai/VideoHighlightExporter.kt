package com.arcform.arcform_ai

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Rect
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Encodes a sequence of composited HUD PNG frames into a shareable H.264 MP4
 * highlight clip using Android's built-in MediaCodec + MediaMuxer APIs.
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

        if (framePaths.isEmpty() || outputPath.isNullOrBlank()) {
            result.error("INVALID_ARGS", "Missing framePaths or outputPath.", null)
            return
        }

        executor.execute {
            try {
                encode(framePaths, repeatCounts, outputPath, width, height, fps)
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
    ) {
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()
        if (outFile.exists()) outFile.delete()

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
        var trackIndex = -1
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
                        trackIndex = muxer.addTrack(codec.outputFormat)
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
                            muxer.writeSampleData(trackIndex, encodedData, bufferInfo)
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
        } finally {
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
