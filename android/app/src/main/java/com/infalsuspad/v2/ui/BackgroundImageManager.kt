package com.infalsuspad.v2.ui

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import com.infalsuspad.v2.model.PadSettings
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Off-main-thread photo importer (proportional resize <= 2560px to filesDir/custom_bg.jpg)
 * and cached loader with software 3-pass BoxBlur fallback for Android 7.0–11 (API 24–30).
 */
object BackgroundImageManager {
    private const val MAX_IMPORT_LONG_EDGE = 2560
    private const val MAX_SW_BLUR_LONG_EDGE = 960

    suspend fun importFromUri(context: Context, uri: Uri): Boolean = withContext(Dispatchers.IO) {
        try {
            val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            context.contentResolver.openInputStream(uri)?.use { stream ->
                BitmapFactory.decodeStream(stream, null, boundsOpts)
            }
            val srcW = boundsOpts.outWidth
            val srcH = boundsOpts.outHeight
            if (srcW <= 0 || srcH <= 0) return@withContext false

            var sampleSize = 1
            while (max(srcW / sampleSize, srcH / sampleSize) > MAX_IMPORT_LONG_EDGE * 2) {
                sampleSize *= 2
            }

            val decodeOpts = BitmapFactory.Options().apply {
                inSampleSize = sampleSize
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            val decoded = context.contentResolver.openInputStream(uri)?.use { stream ->
                BitmapFactory.decodeStream(stream, null, decodeOpts)
            } ?: return@withContext false

            val longEdge = max(decoded.width, decoded.height)
            val finalBmp = if (longEdge > MAX_IMPORT_LONG_EDGE) {
                val scale = MAX_IMPORT_LONG_EDGE.toFloat() / longEdge.toFloat()
                val dstW = (decoded.width * scale).roundToInt().coerceAtLeast(1)
                val dstH = (decoded.height * scale).roundToInt().coerceAtLeast(1)
                val scaled = Bitmap.createScaledBitmap(decoded, dstW, dstH, true)
                if (scaled !== decoded) decoded.recycle()
                scaled
            } else {
                decoded
            }

            val dstFile = PadSettings.customBackgroundFile(context)
            val tmpFile = File(context.filesDir, "custom_bg.jpg.tmp")
            FileOutputStream(tmpFile).use { out ->
                finalBmp.compress(Bitmap.CompressFormat.JPEG, 92, out)
                out.flush()
            }
            finalBmp.recycle()

            if (dstFile.exists()) dstFile.delete()
            tmpFile.renameTo(dstFile)
        } catch (_: Throwable) {
            false
        }
    }

    fun clear(context: Context) {
        try {
            val file = PadSettings.customBackgroundFile(context)
            if (file.exists()) file.delete()
        } catch (_: Throwable) {
        }
    }

    suspend fun loadImageBitmap(
        context: Context,
        softwareBlurRadius: Int
    ): ImageBitmap? = withContext(Dispatchers.Default) {
        val file = PadSettings.customBackgroundFile(context)
        if (!file.exists()) return@withContext null

        try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.absolutePath, bounds)
            val srcW = bounds.outWidth
            val srcH = bounds.outHeight
            if (srcW <= 0 || srcH <= 0) return@withContext null

            val maxEdge = if (softwareBlurRadius > 0) MAX_SW_BLUR_LONG_EDGE else MAX_IMPORT_LONG_EDGE
            var sample = 1
            while (max(srcW / sample, srcH / sample) > maxEdge) {
                sample *= 2
            }

            val opts = BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.ARGB_8888
                inMutable = softwareBlurRadius > 0
            }
            val bmp = BitmapFactory.decodeFile(file.absolutePath, opts) ?: return@withContext null
            if (softwareBlurRadius > 0) {
                applyFastThreePassBoxBlur(bmp, softwareBlurRadius.coerceIn(1, 25))
            }
            bmp.asImageBitmap()
        } catch (_: Throwable) {
            null
        }
    }

    private fun applyFastThreePassBoxBlur(bitmap: Bitmap, radius: Int) {
        val w = bitmap.width
        val h = bitmap.height
        if (w <= 1 || h <= 1) return

        val pixels = IntArray(w * h)
        val temp = IntArray(w * h)
        bitmap.getPixels(pixels, 0, w, 0, 0, w, h)

        val window = radius * 2 + 1
        repeat(3) {
            // Horizontal pass
            for (y in 0 until h) {
                val row = y * w
                var sumR = 0
                var sumG = 0
                var sumB = 0
                for (i in -radius..radius) {
                    val c = pixels[row + i.coerceIn(0, w - 1)]
                    sumR += (c ushr 16) and 0xFF
                    sumG += (c ushr 8) and 0xFF
                    sumB += c and 0xFF
                }
                for (x in 0 until w) {
                    temp[row + x] = (0xFF shl 24) or
                        ((sumR / window) shl 16) or
                        ((sumG / window) shl 8) or
                        (sumB / window)
                    val remC = pixels[row + (x - radius).coerceIn(0, w - 1)]
                    val addC = pixels[row + (x + radius + 1).coerceIn(0, w - 1)]
                    sumR += ((addC ushr 16) and 0xFF) - ((remC ushr 16) and 0xFF)
                    sumG += ((addC ushr 8) and 0xFF) - ((remC ushr 8) and 0xFF)
                    sumB += (addC and 0xFF) - (remC and 0xFF)
                }
            }
            // Vertical pass
            for (x in 0 until w) {
                var sumR = 0
                var sumG = 0
                var sumB = 0
                for (i in -radius..radius) {
                    val c = temp[i.coerceIn(0, h - 1) * w + x]
                    sumR += (c ushr 16) and 0xFF
                    sumG += (c ushr 8) and 0xFF
                    sumB += c and 0xFF
                }
                for (y in 0 until h) {
                    pixels[y * w + x] = (0xFF shl 24) or
                        ((sumR / window) shl 16) or
                        ((sumG / window) shl 8) or
                        (sumB / window)
                    val remC = temp[(y - radius).coerceIn(0, h - 1) * w + x]
                    val addC = temp[(y + radius + 1).coerceIn(0, h - 1) * w + x]
                    sumR += ((addC ushr 16) and 0xFF) - ((remC ushr 16) and 0xFF)
                    sumG += ((addC ushr 8) and 0xFF) - ((remC ushr 8) and 0xFF)
                    sumB += (addC and 0xFF) - (remC and 0xFF)
                }
            }
        }
        bitmap.setPixels(pixels, 0, w, 0, 0, w, h)
    }
}
