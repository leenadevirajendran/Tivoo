package com.example.tivoo.effects

import android.graphics.PointF
import android.os.SystemClock
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.Face
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetector
import com.google.mlkit.vision.face.FaceDetectorOptions
import com.google.mlkit.vision.face.FaceLandmark
import org.webrtc.VideoFrame
import java.util.concurrent.Executor
import java.util.concurrent.ExecutorService
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.max

/**
 * One face, in the upright picture, as fractions of its width and height (0..1).
 * [eyeDistance] is a fraction of the picture's width; [angle] is the head tilt in degrees.
 */
data class FaceShape(
    val eyeCenter: PointF,
    val eyeDistance: Float,
    val angle: Float,
)

/**
 * Finds faces with Google ML Kit on the phone (free, no internet). Runs on a small copy of
 * the camera frame about ten times a second, so the camera stays smooth.
 */
class FaceTracker {
    private val detector: FaceDetector = FaceDetection.getClient(
        FaceDetectorOptions.Builder()
            .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
            .setLandmarkMode(FaceDetectorOptions.LANDMARK_MODE_ALL)
            .setMinFaceSize(0.12f)
            .build()
    )
    private val worker: ExecutorService = Executors.newSingleThreadExecutor()
    // ML Kit can deliver one last result after close() (e.g. when the camera flips);
    // drop it instead of crashing the app.
    private val executor = Executor { task ->
        try {
            worker.execute(task)
        } catch (_: RejectedExecutionException) {
        }
    }
    @Volatile private var closed = false
    private val busy = AtomicBoolean(false)
    private var lastStart = 0L

    @Volatile var faces: List<FaceShape> = emptyList()
        private set
    @Volatile var updatedAt = 0L
        private set
    @Volatile var version = 0
        private set

    /** Starts a search on [frame] unless one is running or the last one was very recent. */
    fun maybeDetect(frame: VideoFrame) {
        val now = SystemClock.uptimeMillis()
        val interval = if (FaceEffectsSettings.lowEnd) INTERVAL_LOW_END_MS else INTERVAL_MS
        if (closed || busy.get() || now - lastStart < interval) return
        val buffer = frame.buffer
        val scale = DETECT_SIDE.toFloat() / max(buffer.width, buffer.height)
        val w = ((buffer.width * scale).toInt() / 2) * 2
        val h = ((buffer.height * scale).toInt() / 2) * 2
        if (w < 16 || h < 16) return

        val small = buffer.cropAndScale(0, 0, buffer.width, buffer.height, w, h)
        val i420 = try {
            small.toI420()
        } finally {
            small.release()
        } ?: return
        val nv21 = try {
            toNv21(i420, w, h)
        } finally {
            i420.release()
        }

        busy.set(true)
        lastStart = now
        val rotation = frame.rotation
        val uprightW = if (rotation % 180 == 0) w else h
        val uprightH = if (rotation % 180 == 0) h else w
        try {
            val image = InputImage.fromByteArray(nv21, w, h, rotation, InputImage.IMAGE_FORMAT_NV21)
            detector.process(image)
                .addOnSuccessListener(executor) { found ->
                    faces = found
                        .sortedByDescending { it.boundingBox.width() }
                        .take(MAX_FACES)
                        .map { toShape(it, uprightW.toFloat(), uprightH.toFloat()) }
                    updatedAt = SystemClock.uptimeMillis()
                    version++
                }
                .addOnCompleteListener(executor) { busy.set(false) }
        } catch (t: Throwable) {
            busy.set(false)
        }
    }

    fun close() {
        closed = true
        try {
            detector.close()
        } catch (_: Throwable) {
        }
        worker.shutdown()
    }

    private fun toShape(face: Face, w: Float, h: Float): FaceShape {
        val box = face.boundingBox
        val left = face.getLandmark(FaceLandmark.LEFT_EYE)?.position
        val right = face.getLandmark(FaceLandmark.RIGHT_EYE)?.position
        val cx: Float
        val cy: Float
        val dist: Float
        val angle: Float
        if (left != null && right != null) {
            cx = (left.x + right.x) / 2f
            cy = (left.y + right.y) / 2f
            dist = max(hypot(left.x - right.x, left.y - right.y), box.width() * 0.25f)
            // Measure the tilt from the eye on the left of the picture to the one on the right.
            // Which eye ML Kit calls "left" flips with the front camera's mirroring, and taking
            // it as-is turned the head (and the sticker) upside down.
            val a = if (left.x <= right.x) left else right
            val b = if (a === left) right else left
            angle = Math.toDegrees(atan2((b.y - a.y).toDouble(), (b.x - a.x).toDouble())).toFloat()
        } else {
            cx = box.exactCenterX()
            cy = box.top + box.height() * 0.42f
            dist = box.width() * 0.4f
            angle = -face.headEulerAngleZ
        }
        return FaceShape(PointF(cx / w, cy / h), dist / w, angle)
    }

    private fun toNv21(i420: VideoFrame.I420Buffer, w: Int, h: Int): ByteArray {
        val out = ByteArray(w * h * 3 / 2)
        val y = i420.dataY
        val u = i420.dataU
        val v = i420.dataV
        val strideY = i420.strideY
        val strideU = i420.strideU
        val strideV = i420.strideV
        var pos = 0
        for (row in 0 until h) {
            y.position(row * strideY)
            y.get(out, pos, w)
            pos += w
        }
        val cw = w / 2
        val ch = h / 2
        for (row in 0 until ch) {
            for (col in 0 until cw) {
                out[pos++] = v.get(row * strideV + col)
                out[pos++] = u.get(row * strideU + col)
            }
        }
        return out
    }

    companion object {
        private const val INTERVAL_MS = 90L
        private const val INTERVAL_LOW_END_MS = 140L
        private const val DETECT_SIDE = 400
        private const val MAX_FACES = 3
    }
}
