package com.example.tivoo.effects

import android.graphics.Matrix
import android.opengl.EGL14
import android.opengl.EGLContext
import android.opengl.GLES20
import android.opengl.GLUtils
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import com.cloudwebrtc.webrtc.video.LocalVideoTrack
import org.webrtc.GlRectDrawer
import org.webrtc.GlTextureFrameBuffer
import org.webrtc.TextureBufferImpl
import org.webrtc.TivooBeautyDrawer
import org.webrtc.VideoFrame
import org.webrtc.VideoFrameDrawer
import org.webrtc.YuvConverter
import java.util.concurrent.atomic.AtomicBoolean

/** What the host picked. Read on the camera thread for every frame. */
object FaceEffectsSettings {
    @Volatile var sticker: String = "none"
    @Volatile var beauty: Float = 0f
    /** Colour filter: a 3x3 matrix (row by row) then 3 offsets (0..1), or null for none. */
    @Volatile var filter: FloatArray? = null
    /** Older phones: a lighter beauty pass and slower face search. */
    @Volatile var lowEnd: Boolean = false

    val active: Boolean get() = sticker != "none" || beauty > 0.01f || filter != null
}

/**
 * Draws beauty and face stickers into the live camera's frames, on the phone's graphics chip.
 * Runs on the camera thread inside the WebRTC pipeline, so the host's preview and every
 * viewer get the same, finished picture. With no effect chosen, frames pass through untouched.
 */
class FaceEffectsProcessor : LocalVideoTrack.ExternalVideoFrameProcessing {
    private class Target(val buffer: GlTextureFrameBuffer) {
        val inUse = AtomicBoolean(false)
    }

    private var glContext: EGLContext? = null
    private var handler: Handler? = null
    private var frameDrawer: VideoFrameDrawer? = null
    private var plainDrawer: GlRectDrawer? = null
    private var beautyDrawer: TivooBeautyDrawer? = null
    private var yuvConverter: YuvConverter? = null
    private val targets = ArrayList<Target>()

    private var stickerTexture = 0
    private var stickerTexW = 0
    private var stickerTexH = 0
    private var stickerDrawnAt = 0L
    private var stickerVersion = -1
    private var stickerName = ""
    private var stickerVisible = false

    // Face finding; if Google's face model can't start, beauty still works.
    private var trackerFailure: String? = null
    private val tracker: FaceTracker? = try {
        FaceTracker()
    } catch (t: Throwable) {
        Log.w(TAG, "Face tracking unavailable", t)
        trackerFailure = "face tracking unavailable: ${FaceEffectsChannel.describe(t)} ${t.message ?: ""}".take(160)
        null
    }
    val trackerError: String? get() = trackerFailure
    private val stickers = StickerRenderer()

    @Volatile private var released = false
    private var failures = 0

    // For the status line in the Effects panel.
    @Volatile var framesSeen = 0L
        private set
    @Volatile var framesDrawn = 0L
        private set
    @Volatile var lastError: String? = null
        private set
    @Volatile var skipReason: String? = null
        private set
    /** How long drawing one frame takes, smoothed (milliseconds). */
    @Volatile var averageMs = 0f
        private set
    val facesInView: Int get() = tracker?.faces?.size ?: 0
    val isStopped: Boolean get() = released

    override fun onFrame(frame: VideoFrame): VideoFrame {
        framesSeen++
        if (released || !FaceEffectsSettings.active) return frame
        return try {
            val started = System.nanoTime()
            val out = process(frame)
            if (out == null) frame else {
                framesDrawn++
                val ms = (System.nanoTime() - started) / 1_000_000f
                averageMs = if (averageMs == 0f) ms else averageMs * 0.95f + ms * 0.05f
                out
            }
        } catch (t: Throwable) {
            failures++
            lastError = FaceEffectsChannel.describe(t).take(140)
            Log.w(TAG, "Effect frame failed ($failures)", t)
            if (failures >= MAX_FAILURES) {
                Log.w(TAG, "Turning face effects off for this camera")
                released = true
            }
            frame
        }
    }

    /** Stops drawing and frees the graphics memory on the camera thread. */
    fun release() {
        released = true
        val h = handler
        if (h == null) {
            tracker?.close()
            return
        }
        h.post {
            releaseGl()
            stickers.release()
            tracker?.close()
        }
    }

    private fun process(frame: VideoFrame): VideoFrame? {
        val context = EGL14.eglGetCurrentContext()
        if (context == null || context == EGL14.EGL_NO_CONTEXT) {
            skipReason = "no graphics context"
            return null
        }
        if (context != glContext) {
            // A new camera thread: the old graphics objects belonged to the old one, so
            // forget them instead of deleting ids that mean something else here.
            forgetGl()
            glContext = context
            handler = Handler(Looper.myLooper() ?: return null)
            frameDrawer = VideoFrameDrawer()
            plainDrawer = GlRectDrawer()
            beautyDrawer = TivooBeautyDrawer(BEAUTY_SHADER)
            yuvConverter = YuvConverter()
        }

        val sticker = FaceEffectsSettings.sticker
        val beauty = FaceEffectsSettings.beauty
        val width = frame.rotatedWidth
        val height = frame.rotatedHeight
        if (width <= 0 || height <= 0) return null

        if (sticker != "none") tracker?.maybeDetect(frame)

        val target = freeTarget(width, height)
        if (target == null) {
            skipReason = "busy"
            return null
        }
        skipReason = null
        target.inUse.set(true)
        try {
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, target.buffer.frameBufferId)
            GLES20.glViewport(0, 0, width, height)
            val filter = FaceEffectsSettings.filter
            val drawer = if (beauty > 0.01f || filter != null) {
                beautyDrawer!!.also {
                    it.strength = beauty
                    it.colorMatrix = filter
                    it.wide = !FaceEffectsSettings.lowEnd
                }
            } else {
                plainDrawer!!
            }
            // Upright picture (rotation applied), so stickers are drawn the way people see it.
            frameDrawer!!.drawFrame(frame, drawer, null, 0, 0, width, height)

            if (sticker != "none" && tracker != null) drawStickers(sticker, tracker, width, height)

            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
            // The encoder and the preview read this picture on other threads.
            GLES20.glFinish()
        } catch (t: Throwable) {
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
            target.inUse.set(false)
            throw t
        }

        val buffer = TextureBufferImpl(
            width, height, VideoFrame.TextureBuffer.Type.RGB, target.buffer.textureId,
            Matrix(), handler, yuvConverter,
        ) { target.inUse.set(false) }
        failures = 0
        return VideoFrame(buffer, 0, frame.timestampNs)
    }

    private fun freeTarget(width: Int, height: Int): Target? {
        // Size changed (camera flipped or quality changed): drop the old pictures once free.
        val stale = targets.filter { (it.buffer.width != width || it.buffer.height != height) && !it.inUse.get() }
        stale.forEach {
            it.buffer.release()
            targets.remove(it)
        }
        targets.firstOrNull { !it.inUse.get() && it.buffer.width == width && it.buffer.height == height }?.let { return it }
        if (targets.size >= MAX_TARGETS) return null
        val buffer = GlTextureFrameBuffer(GLES20.GL_RGBA)
        buffer.setSize(width, height)
        return Target(buffer).also { targets.add(it) }
    }

    private fun drawStickers(sticker: String, tracker: FaceTracker, width: Int, height: Int) {
        val now = SystemClock.uptimeMillis()
        val layerW = width / 2
        val layerH = height / 2
        val animated = sticker == "hearts"
        val needsRedraw = sticker != stickerName ||
            tracker.version != stickerVersion ||
            (animated && now - stickerDrawnAt >= ANIMATION_FRAME_MS) ||
            (stickerVisible && now - tracker.updatedAt > STALE_MS)
        if (needsRedraw) {
            stickerName = sticker
            stickerVersion = tracker.version
            stickerDrawnAt = now
            val layer = stickers.render(sticker, tracker, layerW, layerH, now)
            stickerVisible = layer != null
            if (layer != null) {
                if (stickerTexture == 0) {
                    val ids = IntArray(1)
                    GLES20.glGenTextures(1, ids, 0)
                    stickerTexture = ids[0]
                    GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, stickerTexture)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
                }
                GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, stickerTexture)
                if (stickerTexW != layer.width || stickerTexH != layer.height) {
                    GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, layer, 0)
                    stickerTexW = layer.width
                    stickerTexH = layer.height
                } else {
                    GLUtils.texSubImage2D(GLES20.GL_TEXTURE_2D, 0, 0, 0, layer)
                }
                GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, 0)
            }
        }
        if (!stickerVisible || stickerTexture == 0) return
        GLES20.glEnable(GLES20.GL_BLEND)
        // The layer is premultiplied (Android bitmaps are).
        GLES20.glBlendFunc(GLES20.GL_ONE, GLES20.GL_ONE_MINUS_SRC_ALPHA)
        plainDrawer!!.drawRgb(stickerTexture, FLIP_VERTICAL, stickerTexW, stickerTexH, 0, 0, width, height)
        GLES20.glDisable(GLES20.GL_BLEND)
    }

    private fun forgetGl() {
        stickerTexture = 0
        stickerTexW = 0
        stickerTexH = 0
        stickerVersion = -1
        stickerName = ""
        targets.clear()
        frameDrawer = null
        plainDrawer = null
        beautyDrawer = null
        yuvConverter = null
        glContext = null
    }

    private fun releaseGl() {
        if (glContext == null) return
        if (stickerTexture != 0) {
            GLES20.glDeleteTextures(1, intArrayOf(stickerTexture), 0)
            stickerTexture = 0
            stickerTexW = 0
            stickerTexH = 0
        }
        stickerVersion = -1
        stickerName = ""
        targets.forEach { it.buffer.release() }
        targets.clear()
        frameDrawer?.release()
        plainDrawer?.release()
        beautyDrawer?.release()
        yuvConverter?.release()
        frameDrawer = null
        plainDrawer = null
        beautyDrawer = null
        yuvConverter = null
        glContext = null
    }

    companion object {
        private const val TAG = "TivooFaceEffects"
        private const val MAX_TARGETS = 4
        private const val MAX_FAILURES = 30
        private const val ANIMATION_FRAME_MS = 66L
        private const val STALE_MS = 700L

        /** Bitmaps are stored top row first; WebRTC pictures bottom row first. */
        private val FLIP_VERTICAL = floatArrayOf(
            1f, 0f, 0f, 0f,
            0f, -1f, 0f, 0f,
            0f, 0f, 1f, 0f,
            0f, 1f, 0f, 1f,
        )

        /**
         * Soft skin: blur only where the picture is smooth (keeps eyes, hair and edges sharp),
         * more on skin tones, then a gentle lift in brightness. Then the colour filter, so
         * filters and beauty cost one pass together. `sample(` is WebRTC's sampler.
         */
        private const val BEAUTY_SHADER = """
uniform vec2 texel;
uniform float strength;
uniform float wide;
uniform float useColor;
uniform mat3 colorMat;
uniform vec3 colorOff;
void main() {
  vec4 c = sample(tc);
  vec3 col = c.rgb;
  if (strength > 0.001) {
    vec2 o = texel * 2.5;
    vec3 sum = c.rgb * 4.0;
    sum += sample(tc + vec2(o.x, 0.0)).rgb * 2.0;
    sum += sample(tc - vec2(o.x, 0.0)).rgb * 2.0;
    sum += sample(tc + vec2(0.0, o.y)).rgb * 2.0;
    sum += sample(tc - vec2(0.0, o.y)).rgb * 2.0;
    sum += sample(tc + o).rgb;
    sum += sample(tc - o).rgb;
    sum += sample(tc + vec2(o.x, -o.y)).rgb;
    sum += sample(tc + vec2(-o.x, o.y)).rgb;
    vec3 blur = sum / 16.0;
    if (wide > 0.5) {
      vec2 p = texel * 6.0;
      vec3 far = (sample(tc + vec2(p.x, 0.0)).rgb + sample(tc - vec2(p.x, 0.0)).rgb
                + sample(tc + vec2(0.0, p.y)).rgb + sample(tc - vec2(0.0, p.y)).rgb) * 0.25;
      blur = mix(blur, far, 0.35);
    }
    float edge = 1.0 - smoothstep(0.05, 0.18, length(c.rgb - blur));
    float cb = -0.1687 * c.r - 0.3313 * c.g + 0.5 * c.b;
    float cr = 0.5 * c.r - 0.4187 * c.g - 0.0813 * c.b;
    float skin = smoothstep(-0.26, -0.18, cb) * (1.0 - smoothstep(0.0, 0.05, cb))
               * smoothstep(0.0, 0.04, cr) * (1.0 - smoothstep(0.18, 0.25, cr));
    float amount = strength * edge * mix(0.3, 1.0, skin);
    col = mix(c.rgb, blur, clamp(amount * 0.9, 0.0, 1.0));
    col += strength * 0.07 * (1.0 - col);
  }
  if (useColor > 0.5) {
    col = clamp(colorMat * col + colorOff, 0.0, 1.0);
  }
  gl_FragColor = vec4(col, 1.0);
}
"""
    }
}
