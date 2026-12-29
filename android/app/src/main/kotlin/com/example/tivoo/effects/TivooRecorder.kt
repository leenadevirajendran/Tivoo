package com.example.tivoo.effects

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.media.MediaRecorder
import android.opengl.GLES20
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import android.view.Surface
import org.webrtc.EglBase
import org.webrtc.GlRectDrawer
import org.webrtc.VideoFrame
import org.webrtc.VideoFrameDrawer
import org.webrtc.VideoSink
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Records the camera track to an MP4 file: the picture exactly as the camera track carries it
 * (so filters, beauty and stickers from the effects engine are in the video), cropped to 9:16
 * like the preview, plus the phone's microphone. Used by the Post camera.
 *
 * Add it to the video track as a sink, then call [stop] (off the main thread) to finish the file.
 */
class TivooRecorder(
    private val path: String,
    withAudio: Boolean,
    private val maxSide: Int,
    private val sharedContext: EglBase.Context?,
) : VideoSink {
    private class Pending(val video: Boolean, val data: ByteArray, val ptsUs: Long, val flags: Int)

    private val startNs = System.nanoTime()
    private val muxer = MediaMuxer(path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    private val muxLock = Any()
    private var muxerStarted = false
    private var videoTrack = -1
    private var audioTrack = -1
    private var lastVideoPts = -1L
    private var lastAudioPts = -1L
    private val pending = ArrayList<Pending>()

    @Volatile private var running = true

    // Video: frames are drawn on this thread into the encoder's input surface.
    private val videoThread = HandlerThread("TivooRecorderVideo").apply { start() }
    private val videoHandler = Handler(videoThread.looper)
    private val drawing = AtomicBoolean(false)
    private var encoder: MediaCodec? = null
    private var inputSurface: Surface? = null
    private var egl: EglBase? = null
    private var drawer: GlRectDrawer? = null
    private var frameDrawer: VideoFrameDrawer? = null
    private var width = 0
    private var height = 0
    private val videoInfo = MediaCodec.BufferInfo()

    // Audio: read from the microphone on its own thread.
    private val audioRecord: AudioRecord? = if (withAudio) openMic() else null
    private val hasAudio = audioRecord != null
    private var audioThread: Thread? = null

    @Volatile var failure: String? = null
        private set
    @Volatile var framesWritten = 0
        private set

    init {
        if (audioRecord != null) {
            audioThread = Thread({ audioLoop(audioRecord) }, "TivooRecorderAudio").apply { start() }
        }
    }

    // ---------------------------------------------------------------- video

    override fun onFrame(frame: VideoFrame) {
        if (!running || failure != null) return
        // Still busy with the last picture: skip this one rather than queue up and fall behind.
        if (!drawing.compareAndSet(false, true)) return
        val atNs = System.nanoTime()
        frame.retain()
        val posted = videoHandler.post {
            try {
                if (running) drawFrame(frame, atNs)
            } catch (t: Throwable) {
                Log.w(TAG, "Recording frame failed", t)
                failure = FaceEffectsChannel.describe(t)
            } finally {
                frame.release()
                drawing.set(false)
            }
        }
        if (!posted) {
            frame.release()
            drawing.set(false)
        }
    }

    private fun drawFrame(frame: VideoFrame, atNs: Long) {
        if (encoder == null) startEncoder(frame.rotatedWidth, frame.rotatedHeight)
        val e = egl ?: return
        GLES20.glViewport(0, 0, width, height)
        GLES20.glClearColor(0f, 0f, 0f, 1f)
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)
        // Fill the video like the preview does: scale to cover and cut the overflow evenly.
        val fw = frame.rotatedWidth.toFloat()
        val fh = frame.rotatedHeight.toFloat()
        val scale = max(width / fw, height / fh)
        val dw = (fw * scale).roundToInt()
        val dh = (fh * scale).roundToInt()
        frameDrawer!!.drawFrame(frame, drawer!!, null, (width - dw) / 2, (height - dh) / 2, dw, dh)
        e.swapBuffers(atNs - startNs)
        framesWritten++
        drainVideo(false)
    }

    private fun startEncoder(frameW: Int, frameH: Int) {
        // Reels are 9:16 (16:9 if the phone is sideways), whatever shape the camera gives:
        // the longer side is capped, and the sizes suit every encoder.
        val portrait = frameH >= frameW
        val longSide = minOf(maxSide, max(frameW, frameH)).toFloat()
        val shortSide = align16(longSide * 9f / 16f)
        val long = align16(longSide)
        width = if (portrait) shortSide else long
        height = if (portrait) long else shortSide
        val bitrate = (width * height * FRAME_RATE * 0.14f).toInt().coerceIn(1_500_000, 8_000_000)
        val format = MediaFormat.createVideoFormat(MIME_VIDEO, width, height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
            setInteger(MediaFormat.KEY_FRAME_RATE, FRAME_RATE)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }
        val codec = MediaCodec.createEncoderByType(MIME_VIDEO)
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        val surface = codec.createInputSurface()
        codec.start()
        encoder = codec
        inputSurface = surface
        // Share the camera's graphics context so its pictures can be drawn here.
        val base = try {
            EglBase.create(sharedContext, EglBase.CONFIG_RECORDABLE)
        } catch (t: Throwable) {
            Log.w(TAG, "Shared graphics context failed; using a separate one", t)
            EglBase.create(null, EglBase.CONFIG_RECORDABLE)
        }
        base.createSurface(surface)
        base.makeCurrent()
        egl = base
        drawer = GlRectDrawer()
        frameDrawer = VideoFrameDrawer()
        Log.i(TAG, "Recording ${width}x$height at ${bitrate / 1000} kbps, sound: $hasAudio")
    }

    private fun drainVideo(endOfStream: Boolean) {
        val codec = encoder ?: return
        var idleTries = 0
        while (true) {
            val index = codec.dequeueOutputBuffer(videoInfo, if (endOfStream) 10_000 else 0)
            when {
                index == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                    if (!endOfStream || ++idleTries > 100) return
                }
                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> synchronized(muxLock) {
                    videoTrack = muxer.addTrack(codec.outputFormat)
                    maybeStartMuxer()
                }
                index >= 0 -> {
                    val buffer = codec.getOutputBuffer(index)
                    val config = (videoInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0
                    if (buffer != null && !config && videoInfo.size > 0) {
                        write(true, buffer, videoInfo)
                    }
                    codec.releaseOutputBuffer(index, false)
                    if ((videoInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) return
                }
            }
        }
    }

    // ---------------------------------------------------------------- audio

    @SuppressLint("MissingPermission") // The Post camera asks for the microphone first.
    private fun openMic(): AudioRecord? {
        return try {
            val minSize = AudioRecord.getMinBufferSize(SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            if (minSize <= 0) return null
            val record = AudioRecord(
                MediaRecorder.AudioSource.CAMCORDER,
                SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
                max(minSize * 2, 8192),
            )
            if (record.state != AudioRecord.STATE_INITIALIZED) {
                record.release()
                null
            } else {
                record
            }
        } catch (t: Throwable) {
            Log.w(TAG, "Microphone not available; recording without sound", t)
            null
        }
    }

    private fun audioLoop(record: AudioRecord) {
        var codec: MediaCodec? = null
        try {
            val format = MediaFormat.createAudioFormat(MIME_AUDIO, SAMPLE_RATE, 1).apply {
                setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
                setInteger(MediaFormat.KEY_BIT_RATE, 96_000)
                setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, CHUNK * 2)
            }
            codec = MediaCodec.createEncoderByType(MIME_AUDIO)
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()
            record.startRecording()
            val info = MediaCodec.BufferInfo()
            val chunk = ByteArray(CHUNK)
            var firstUs = -1L
            var samples = 0L
            while (running) {
                val read = record.read(chunk, 0, chunk.size)
                if (read <= 0) continue
                if (firstUs < 0) {
                    // When the first sample was heard, on the same clock as the video.
                    val chunkUs = (read / 2) * 1_000_000L / SAMPLE_RATE
                    firstUs = max(0L, (System.nanoTime() - startNs) / 1000 - chunkUs)
                }
                val ptsUs = firstUs + samples * 1_000_000L / SAMPLE_RATE
                samples += read / 2
                val index = codec.dequeueInputBuffer(10_000)
                if (index >= 0) {
                    val input = codec.getInputBuffer(index) ?: continue
                    input.clear()
                    input.put(chunk, 0, read)
                    codec.queueInputBuffer(index, 0, read, ptsUs, 0)
                }
                drainAudio(codec, info, false)
            }
            val index = codec.dequeueInputBuffer(10_000)
            if (index >= 0) {
                val ptsUs = max(0L, firstUs) + samples * 1_000_000L / SAMPLE_RATE
                codec.queueInputBuffer(index, 0, 0, ptsUs, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            }
            drainAudio(codec, info, true)
        } catch (t: Throwable) {
            Log.w(TAG, "Recording sound failed", t)
        } finally {
            try {
                record.stop()
            } catch (_: Throwable) {
            }
            record.release()
            try {
                codec?.stop()
            } catch (_: Throwable) {
            }
            codec?.release()
        }
    }

    private fun drainAudio(codec: MediaCodec, info: MediaCodec.BufferInfo, endOfStream: Boolean) {
        var idleTries = 0
        while (true) {
            val index = codec.dequeueOutputBuffer(info, if (endOfStream) 10_000 else 0)
            when {
                index == MediaCodec.INFO_TRY_AGAIN_LATER -> {
                    if (!endOfStream || ++idleTries > 50) return
                }
                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> synchronized(muxLock) {
                    audioTrack = muxer.addTrack(codec.outputFormat)
                    maybeStartMuxer()
                }
                index >= 0 -> {
                    val buffer = codec.getOutputBuffer(index)
                    val config = (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0
                    if (buffer != null && !config && info.size > 0) write(false, buffer, info)
                    codec.releaseOutputBuffer(index, false)
                    if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) return
                }
            }
        }
    }

    // ---------------------------------------------------------------- file

    /** The file can start once it knows every stream; samples that come earlier wait here. */
    private fun maybeStartMuxer() {
        if (muxerStarted || videoTrack < 0 || (hasAudio && audioTrack < 0)) return
        muxer.start()
        muxerStarted = true
        val info = MediaCodec.BufferInfo()
        for (p in pending) {
            info.set(0, p.data.size, p.ptsUs, p.flags)
            writeLocked(p.video, ByteBuffer.wrap(p.data), info)
        }
        pending.clear()
    }

    private fun write(video: Boolean, buffer: ByteBuffer, info: MediaCodec.BufferInfo) {
        buffer.position(info.offset)
        buffer.limit(info.offset + info.size)
        synchronized(muxLock) {
            if (muxerStarted) {
                writeLocked(video, buffer, info)
            } else if (pending.size < MAX_PENDING) {
                val copy = ByteArray(info.size)
                buffer.get(copy)
                pending.add(Pending(video, copy, info.presentationTimeUs, info.flags))
            }
        }
    }

    private fun writeLocked(video: Boolean, buffer: ByteBuffer, info: MediaCodec.BufferInfo) {
        // Times must only go forward within a stream.
        if (video) {
            if (info.presentationTimeUs <= lastVideoPts) info.presentationTimeUs = lastVideoPts + 1
            lastVideoPts = info.presentationTimeUs
            muxer.writeSampleData(videoTrack, buffer, info)
        } else {
            if (info.presentationTimeUs <= lastAudioPts) info.presentationTimeUs = lastAudioPts + 1
            lastAudioPts = info.presentationTimeUs
            muxer.writeSampleData(audioTrack, buffer, info)
        }
    }

    /**
     * Finishes the file. Blocks for up to a few seconds, so call it off the main thread.
     * Returns true when a playable video was written.
     */
    fun stop(): Boolean {
        running = false
        audioThread?.join(3000)
        val done = CountDownLatch(1)
        videoHandler.post {
            try {
                encoder?.let {
                    it.signalEndOfInputStream()
                    drainVideo(true)
                }
            } catch (t: Throwable) {
                Log.w(TAG, "Finishing the video failed", t)
            } finally {
                releaseVideo()
                done.countDown()
            }
        }
        done.await(5, TimeUnit.SECONDS)
        videoThread.quitSafely()
        val ok = synchronized(muxLock) {
            val started = muxerStarted
            try {
                if (started) muxer.stop()
            } catch (t: Throwable) {
                Log.w(TAG, "Closing the file failed", t)
                failure = failure ?: FaceEffectsChannel.describe(t)
            }
            try {
                muxer.release()
            } catch (_: Throwable) {
            }
            muxerStarted = false
            started && lastVideoPts >= 0
        }
        if (!ok) File(path).delete()
        return ok && failure == null
    }

    private fun releaseVideo() {
        try {
            encoder?.stop()
        } catch (_: Throwable) {
        }
        encoder?.release()
        encoder = null
        drawer?.release()
        frameDrawer?.release()
        egl?.release()
        inputSurface?.release()
        drawer = null
        frameDrawer = null
        egl = null
        inputSurface = null
    }

    private fun align16(v: Float): Int = max(16, (v / 16f).roundToInt() * 16)

    companion object {
        private const val TAG = "TivooRecorder"
        private const val MIME_VIDEO = "video/avc"
        private const val MIME_AUDIO = "audio/mp4a-latm"
        private const val FRAME_RATE = 30
        private const val SAMPLE_RATE = 44_100
        private const val CHUNK = 4096
        private const val MAX_PENDING = 600
    }
}
