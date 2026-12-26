package com.arcform.arcform_ai

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import kotlin.math.min

/**
 * Lightweight native frame extractor replacing the deprecated ffmpeg_kit_flutter package.
 *
 * Registration inside MainActivity.kt (after running scripts/bootstrap_platforms.ps1):
 *   override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
 *       super.configureFlutterEngine(flutterEngine)
 *       VideoFrameExtractor.register(this, flutterEngine.dartExecutor.binaryMessenger)
 *   }
 */
class VideoFrameExtractor(private val context: Context) : MethodChannel.MethodCallHandler {

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    companion object {
        private const val CHANNEL = "com.arcform.shotcoach/frame_extractor"

        fun register(context: Context, messenger: BinaryMessenger) {
            val channel = MethodChannel(messenger, CHANNEL)
            channel.setMethodCallHandler(VideoFrameExtractor(context.applicationContext))
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "extractFrames") {
            result.notImplemented()
            return
        }

        val videoPath = call.argument<String>("videoPath")
        val targetFps = (call.argument<Int>("targetFps") ?: 15).coerceIn(5, 30)
        val maxDurationSec = (call.argument<Int>("maxDurationSec") ?: 10).coerceIn(1, 30)

        if (videoPath.isNullOrBlank() || !File(videoPath).exists()) {
            result.error("INVALID_PATH", "Video file does not exist.", null)
            return
        }

        executor.execute {
            val retriever = MediaMetadataRetriever()
            try {
                retriever.setDataSource(videoPath)
                val durationMs = retriever
                    .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                    ?.toLongOrNull() ?: 0L

                if (durationMs <= 0L) {
                    postError(result, "EMPTY_VIDEO", "Could not read video duration.")
                    return@execute
                }

                val cappedDurationMs = min(durationMs, maxDurationSec * 1000L)
                val stepMs = (1000L / targetFps).coerceAtLeast(33L)

                val outDir = File(context.cacheDir, "arcform_frames_${System.currentTimeMillis()}")
                outDir.mkdirs()

                val frames = ArrayList<Map<String, Any>>()
                var tsMs = 0L
                var index = 0

                while (tsMs <= cappedDurationMs) {
                    val bitmap = retriever.getFrameAtTime(
                        tsMs * 1000L,
                        MediaMetadataRetriever.OPTION_CLOSEST,
                    )
                    if (bitmap != null) {
                        val resized = downscaleIfNeeded(bitmap, maxSide = 960)
                        val file = File(outDir, "frame_${index.toString().padStart(4, '0')}.jpg")
                        FileOutputStream(file).use { stream ->
                            resized.compress(Bitmap.CompressFormat.JPEG, 82, stream)
                        }

                        frames.add(
                            mapOf(
                                "path" to file.absolutePath,
                                "timestampMs" to tsMs.toInt(),
                                "width" to resized.width,
                                "height" to resized.height,
                            ),
                        )

                        if (resized !== bitmap) resized.recycle()
                        bitmap.recycle()
                        index++
                    }
                    tsMs += stepMs
                }

                mainHandler.post { result.success(frames) }
            } catch (e: Exception) {
                postError(result, "EXTRACT_FAILED", e.message ?: "Frame extraction failed.")
            } finally {
                try {
                    retriever.release()
                } catch (_: Exception) {
                }
            }
        }
    }

    private fun downscaleIfNeeded(src: Bitmap, maxSide: Int): Bitmap {
        val largest = maxOf(src.width, src.height)
        if (largest <= maxSide) return src
        val ratio = maxSide.toFloat() / largest.toFloat()
        val w = (src.width * ratio).toInt().coerceAtLeast(1)
        val h = (src.height * ratio).toInt().coerceAtLeast(1)
        return Bitmap.createScaledBitmap(src, w, h, true)
    }

    private fun postError(result: MethodChannel.Result, code: String, message: String) {
        mainHandler.post { result.error(code, message, null) }
    }
}
