package com.example.tivoo.effects

import android.graphics.Bitmap
import android.graphics.BlurMaskFilter
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import kotlin.math.cos
import kotlin.math.sin

/**
 * Draws the chosen face sticker on a transparent picture, following each face.
 * Everything is drawn around the point between the eyes, in steps of "d" (the distance
 * between the eyes), and turned with the head, so it fits any face size and tilt.
 */
class StickerRenderer {
    private var bitmap: Bitmap? = null
    private var canvas: Canvas? = null
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val path = Path()
    private val rect = RectF()

    // Smoothed faces, so stickers glide instead of jumping between detections.
    private var smooth: List<FloatArray> = emptyList()
    private var seenVersion = -1

    fun bitmap(): Bitmap? = bitmap

    /** Redraws the sticker layer at [w] x [h]. Returns the layer, or null when no face is in view. */
    fun render(sticker: String, tracker: FaceTracker, w: Int, h: Int, nowMs: Long): Bitmap? {
        if (bitmap?.width != w || bitmap?.height != h) {
            bitmap?.recycle()
            bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            canvas = Canvas(bitmap!!)
        }
        val bmp = bitmap!!
        val c = canvas!!
        bmp.eraseColor(Color.TRANSPARENT)

        if (nowMs - tracker.updatedAt > STALE_MS) {
            smooth = emptyList()
            return null
        }
        if (tracker.version != seenVersion) {
            seenVersion = tracker.version
            smooth = blend(smooth, tracker.faces)
        }
        val t = nowMs / 1000f
        for (f in smooth) {
            val cx = f[0] * w
            val cy = f[1] * h
            val d = f[2] * w
            c.save()
            c.translate(cx, cy)
            c.rotate(f[3])
            when (sticker) {
                "crown" -> crown(c, d)
                "bunny" -> bunny(c, d)
                "cat" -> cat(c, d)
                "dog" -> dog(c, d)
                "halo" -> halo(c, d)
                "devil" -> devil(c, d)
                "flowers" -> flowers(c, d)
                "glasses" -> glasses(c, d)
                "hearts" -> hearts(c, d, t)
            }
            c.restore()
        }
        return bmp
    }

    fun release() {
        bitmap?.recycle()
        bitmap = null
        canvas = null
    }

    private fun blend(old: List<FloatArray>, faces: List<FaceShape>): List<FloatArray> {
        return faces.mapIndexed { i, f ->
            val next = floatArrayOf(f.eyeCenter.x, f.eyeCenter.y, f.eyeDistance, f.angle)
            val prev = old.getOrNull(i) ?: return@mapIndexed next
            // A big jump is a different face (or a fast move): follow it at once.
            if (kotlin.math.abs(prev[0] - next[0]) > 0.2f) return@mapIndexed next
            FloatArray(4) { k -> prev[k] + (next[k] - prev[k]) * SMOOTHING }
        }
    }

    // ---------------------------------------------------------------- stickers

    private fun crown(c: Canvas, d: Float) {
        val base = -1.35f * d
        val half = 1.05f * d
        val top = base - 1.05f * d
        path.reset()
        path.moveTo(-half, base)
        path.lineTo(-half, base - 0.55f * d)
        path.lineTo(-half * 0.5f, base - 0.25f * d)
        path.lineTo(0f, top)
        path.lineTo(half * 0.5f, base - 0.25f * d)
        path.lineTo(half, base - 0.55f * d)
        path.lineTo(half, base)
        path.close()
        paint.shader = LinearGradient(0f, top, 0f, base, intArrayOf(0xFFFFF1A8.toInt(), 0xFFFFC107.toInt(), 0xFFC17900.toInt()), null, Shader.TileMode.CLAMP)
        c.drawPath(path, paint)
        paint.shader = null
        stroke.color = 0xFF8D5A00.toInt()
        stroke.strokeWidth = 0.05f * d
        c.drawPath(path, stroke)
        // Band and jewels.
        paint.color = 0xFFB8860B.toInt()
        rect.set(-half, base - 0.18f * d, half, base)
        c.drawRect(rect, paint)
        jewel(c, 0f, base - 0.09f * d, 0.1f * d, 0xFFE53935.toInt())
        jewel(c, -half * 0.55f, base - 0.09f * d, 0.08f * d, 0xFF1E88E5.toInt())
        jewel(c, half * 0.55f, base - 0.09f * d, 0.08f * d, 0xFF1E88E5.toInt())
        jewel(c, 0f, top + 0.05f * d, 0.09f * d, 0xFFE53935.toInt())
        jewel(c, -half, base - 0.58f * d, 0.07f * d, 0xFFFFFFFF.toInt())
        jewel(c, half, base - 0.58f * d, 0.07f * d, 0xFFFFFFFF.toInt())
    }

    private fun jewel(c: Canvas, x: Float, y: Float, r: Float, color: Int) {
        paint.color = color
        c.drawCircle(x, y, r, paint)
        paint.color = 0xAAFFFFFF.toInt()
        c.drawCircle(x - r * 0.35f, y - r * 0.35f, r * 0.35f, paint)
    }

    private fun bunny(c: Canvas, d: Float) {
        for (side in intArrayOf(-1, 1)) {
            c.save()
            c.translate(side * 0.55f * d, -1.55f * d)
            c.rotate(side * 14f)
            rect.set(-0.32f * d, -1.6f * d, 0.32f * d, 0.1f * d)
            paint.color = 0xFFFFFFFF.toInt()
            c.drawOval(rect, paint)
            stroke.color = 0x33000000
            stroke.strokeWidth = 0.03f * d
            c.drawOval(rect, stroke)
            rect.set(-0.17f * d, -1.38f * d, 0.17f * d, -0.05f * d)
            paint.color = 0xFFF8A5C2.toInt()
            c.drawOval(rect, paint)
            c.restore()
        }
        nose(c, d, 0xFFF06292.toInt(), 0.17f)
        // Two front teeth under the nose.
        paint.color = 0xFFFFFFFF.toInt()
        rect.set(-0.12f * d, 1.0f * d, -0.01f * d, 1.22f * d)
        c.drawRoundRect(rect, 0.03f * d, 0.03f * d, paint)
        rect.set(0.01f * d, 1.0f * d, 0.12f * d, 1.22f * d)
        c.drawRoundRect(rect, 0.03f * d, 0.03f * d, paint)
    }

    private fun cat(c: Canvas, d: Float) {
        for (side in intArrayOf(-1, 1)) {
            val x = side * 0.75f * d
            path.reset()
            path.moveTo(x - 0.4f * d, -1.25f * d)
            path.lineTo(x + side * 0.15f * d, -2.05f * d)
            path.lineTo(x + 0.4f * d, -1.25f * d)
            path.close()
            paint.color = 0xFFFF9F43.toInt()
            c.drawPath(path, paint)
            path.reset()
            path.moveTo(x - 0.22f * d, -1.32f * d)
            path.lineTo(x + side * 0.1f * d, -1.8f * d)
            path.lineTo(x + 0.22f * d, -1.32f * d)
            path.close()
            paint.color = 0xFFFFC1D6.toInt()
            c.drawPath(path, paint)
        }
        nose(c, d, 0xFFFF6F91.toInt(), 0.14f)
        whiskers(c, d)
    }

    private fun dog(c: Canvas, d: Float) {
        for (side in intArrayOf(-1, 1)) {
            c.save()
            c.translate(side * 1.05f * d, -0.75f * d)
            c.rotate(side * -18f)
            rect.set(-0.32f * d, -0.35f * d, 0.32f * d, 1.25f * d)
            paint.color = 0xFF8D5A3B.toInt()
            c.drawOval(rect, paint)
            rect.set(-0.18f * d, -0.15f * d, 0.18f * d, 1.0f * d)
            paint.color = 0xFF6D4127.toInt()
            c.drawOval(rect, paint)
            c.restore()
        }
        // Nose with a shine, then a tongue under the mouth.
        rect.set(-0.24f * d, 0.6f * d, 0.24f * d, 0.92f * d)
        paint.color = 0xFF1B1B1B.toInt()
        c.drawOval(rect, paint)
        paint.color = 0x88FFFFFF.toInt()
        c.drawCircle(-0.08f * d, 0.68f * d, 0.05f * d, paint)
        rect.set(-0.2f * d, 1.4f * d, 0.2f * d, 1.95f * d)
        paint.color = 0xFFFF6F91.toInt()
        c.drawRoundRect(rect, 0.2f * d, 0.2f * d, paint)
        stroke.color = 0xFFD84A6E.toInt()
        stroke.strokeWidth = 0.03f * d
        c.drawLine(0f, 1.45f * d, 0f, 1.75f * d, stroke)
    }

    private fun halo(c: Canvas, d: Float) {
        rect.set(-0.95f * d, -2.15f * d, 0.95f * d, -1.7f * d)
        stroke.color = 0xFFFFE082.toInt()
        stroke.strokeWidth = 0.22f * d
        stroke.maskFilter = BlurMaskFilter(0.18f * d, BlurMaskFilter.Blur.NORMAL)
        c.drawOval(rect, stroke)
        stroke.maskFilter = null
        stroke.color = 0xFFFFD54F.toInt()
        stroke.strokeWidth = 0.1f * d
        c.drawOval(rect, stroke)
        stroke.color = 0xCCFFFFFF.toInt()
        stroke.strokeWidth = 0.03f * d
        c.drawOval(rect, stroke)
    }

    private fun devil(c: Canvas, d: Float) {
        for (side in intArrayOf(-1, 1)) {
            val s = side.toFloat()
            path.reset()
            path.moveTo(s * 0.35f * d, -1.25f * d)
            path.quadTo(s * 0.45f * d, -1.95f * d, s * 1.0f * d, -2.25f * d)
            path.quadTo(s * 0.8f * d, -1.7f * d, s * 0.85f * d, -1.15f * d)
            path.close()
            paint.shader = LinearGradient(0f, -2.25f * d, 0f, -1.15f * d, intArrayOf(0xFFFF5252.toInt(), 0xFFB71C1C.toInt()), null, Shader.TileMode.CLAMP)
            c.drawPath(path, paint)
            paint.shader = null
            stroke.color = 0xFF7F0000.toInt()
            stroke.strokeWidth = 0.035f * d
            c.drawPath(path, stroke)
        }
    }

    private fun flowers(c: Canvas, d: Float) {
        val colors = intArrayOf(0xFFFF80AB.toInt(), 0xFFFFD54F.toInt(), 0xFFB388FF.toInt(), 0xFFFF8A80.toInt())
        val count = 7
        for (i in 0 until count) {
            val f = i / (count - 1f)
            val x = (-1.25f + 2.5f * f) * d
            // Follow the round of the head: higher in the middle.
            val y = (-1.25f - 0.35f * sin(Math.PI * f).toFloat()) * d
            val r = (if (i % 2 == 0) 0.26f else 0.21f) * d
            if (i < count - 1) {
                paint.color = 0xFF66BB6A.toInt()
                rect.set(x + r * 0.6f, y - r * 0.25f, x + r * 1.8f, y + r * 0.35f)
                c.drawOval(rect, paint)
            }
            paint.color = colors[i % colors.size]
            for (p in 0 until 5) {
                val a = Math.toRadians(p * 72.0 - 90.0)
                c.drawCircle(x + cos(a).toFloat() * r * 0.62f, y + sin(a).toFloat() * r * 0.62f, r * 0.5f, paint)
            }
            paint.color = 0xFFFFF59D.toInt()
            c.drawCircle(x, y, r * 0.38f, paint)
        }
    }

    private fun glasses(c: Canvas, d: Float) {
        stroke.color = 0xFF111111.toInt()
        stroke.strokeWidth = 0.07f * d
        for (side in intArrayOf(-1, 1)) {
            val x = side * 0.5f * d
            rect.set(x - 0.42f * d, -0.28f * d, x + 0.42f * d, 0.3f * d)
            paint.shader = LinearGradient(0f, -0.28f * d, 0f, 0.3f * d, intArrayOf(0xF0303A4A.toInt(), 0xF0101418.toInt()), null, Shader.TileMode.CLAMP)
            c.drawRoundRect(rect, 0.2f * d, 0.2f * d, paint)
            paint.shader = null
            c.drawRoundRect(rect, 0.2f * d, 0.2f * d, stroke)
            // Shine.
            paint.color = 0x55FFFFFF
            rect.set(x - 0.3f * d, -0.2f * d, x - 0.05f * d, -0.1f * d)
            c.drawRoundRect(rect, 0.05f * d, 0.05f * d, paint)
            // Arm towards the ear.
            c.drawLine(side * 0.92f * d, -0.15f * d, side * 1.2f * d, -0.22f * d, stroke)
        }
        c.drawLine(-0.08f * d, -0.12f * d, 0.08f * d, -0.12f * d, stroke)
    }

    private fun hearts(c: Canvas, d: Float, t: Float) {
        val count = 6
        for (i in 0 until count) {
            val phase = ((t * 0.35f + i / count.toFloat()) % 1f)
            val a = (t * 0.9f + i * (2 * Math.PI / count)).toFloat()
            val x = cos(a) * 1.45f * d
            val y = (-0.4f - phase * 1.9f) * d + sin(a) * 0.25f * d
            val size = (0.22f + 0.1f * sin(t * 3f + i)) * d
            val alpha = (255 * (1f - phase * 0.7f)).toInt().coerceIn(60, 255)
            heart(c, x, y, size, Color.argb(alpha, 255, if (i % 2 == 0) 64 else 105, if (i % 2 == 0) 129 else 180))
        }
    }

    private fun heart(c: Canvas, x: Float, y: Float, s: Float, color: Int) {
        path.reset()
        path.moveTo(x, y + s * 0.9f)
        path.cubicTo(x - s * 1.4f, y, x - s * 0.7f, y - s * 1.0f, x, y - s * 0.35f)
        path.cubicTo(x + s * 0.7f, y - s * 1.0f, x + s * 1.4f, y, x, y + s * 0.9f)
        path.close()
        paint.color = color
        c.drawPath(path, paint)
    }

    private fun nose(c: Canvas, d: Float, color: Int, size: Float) {
        rect.set(-size * d, 0.62f * d, size * d, (0.62f + size * 1.4f) * d)
        paint.shader = RadialGradient(-0.04f * d, 0.7f * d, size * d * 1.4f, intArrayOf(0xFFFFFFFF.toInt(), color), floatArrayOf(0f, 0.45f), Shader.TileMode.CLAMP)
        c.drawOval(rect, paint)
        paint.shader = null
    }

    private fun whiskers(c: Canvas, d: Float) {
        stroke.color = 0xDD2B2B2B.toInt()
        stroke.strokeWidth = 0.035f * d
        for (side in intArrayOf(-1, 1)) {
            for (k in -1..1) {
                c.drawLine(side * 0.3f * d, (0.95f + k * 0.08f) * d, side * 1.05f * d, (0.85f + k * 0.2f) * d, stroke)
            }
        }
    }

    companion object {
        private const val STALE_MS = 700L
        private const val SMOOTHING = 0.55f
    }
}
