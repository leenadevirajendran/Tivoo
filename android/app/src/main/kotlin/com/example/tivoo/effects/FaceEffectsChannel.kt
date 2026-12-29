package com.example.tivoo.effects

import android.os.Handler
import android.os.Looper
import android.util.Log
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.utils.EglUtils
import com.cloudwebrtc.webrtc.video.LocalVideoTrack
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.webrtc.VideoTrack

/**
 * "tivoo/face_effects": Flutter attaches the effects to the camera track, then picks the
 * sticker, beauty strength and colour filter, and can record the track to a file (Post
 * camera). See lib/core/services/face_effects.dart.
 */
object FaceEffectsChannel {
    private var track: LocalVideoTrack? = null
    private var processor: FaceEffectsProcessor? = null
    private var engine: FlutterEngine? = null

    fun register(flutterEngine: FlutterEngine) {
        engine = flutterEngine
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tivoo/face_effects").setMethodCallHandler { call, result ->
            when (call.method) {
                "attach" -> result.success(attach(call.argument<String>("trackId") ?: ""))
                "status" -> result.success(status())
                "detach" -> {
                    detach()
                    result.success(null)
                }
                "setEffect" -> {
                    FaceEffectsSettings.sticker = call.argument<String>("sticker") ?: "none"
                    FaceEffectsSettings.beauty =
                        (call.argument<Double>("beauty") ?: 0.0).toFloat().coerceIn(0f, 1f)
                    val filter = call.argument<List<Number>>("filter")
                    FaceEffectsSettings.filter =
                        if (filter != null && filter.size >= 12) FloatArray(12) { filter[it].toFloat() } else null
                    FaceEffectsSettings.lowEnd = call.argument<Boolean>("lowEnd") ?: false
                    result.success(null)
                }
                "startRecording" -> result.success(
                    startRecording(
                        call.argument<String>("trackId") ?: "",
                        call.argument<String>("path") ?: "",
                        call.argument<Boolean>("audio") ?: true,
                        call.argument<Int>("maxSide") ?: 1280,
                    )
                )
                "stopRecording" -> stopRecording { result.success(it) }
                else -> result.notImplemented()
            }
        }
    }

    /** "ok", or a short reason it couldn't attach (shown to the host for support). */
    private fun attach(trackId: String): String {
        shared = false
        return attachInner(trackId).also { lastAttach = it }
    }

    private fun attachInner(trackId: String): String {
        if (trackId.isEmpty()) return "no camera id"
        return try {
            // Use this screen's own WebRTC plugin. FlutterWebRTCPlugin.sharedSingleton is replaced
            // whenever another Flutter engine starts (the live keep-alive service makes one),
            // and that copy doesn't know the camera.
            val local = findCamera(trackId) ?: return lastFind
            if (local === track && processor != null) return "ok"
            detach()
            val next = FaceEffectsProcessor()
            local.addProcessor(next)
            track = local
            processor = next
            "ok"
        } catch (t: Throwable) {
            Log.w(TAG, "Could not attach to the camera", t)
            "error ${describe(t)}"
        }
    }

    private const val TAG = "TivooFaceEffects"
    private var lastFind = "camera not found"

    /** "NullPointerException at Class.method:line", for the status line. */
    fun describe(t: Throwable): String {
        val at = t.stackTrace.firstOrNull()?.let { " at ${it.className.substringAfterLast('.')}.${it.methodName}:${it.lineNumber}" } ?: ""
        return "${t.javaClass.simpleName}$at"
    }

    /**
     * The camera's WebRTC track. Several copies of the WebRTC plugin can exist (each Flutter
     * engine makes one, and a stopped one can't be asked anything), so try each live copy.
     */
    private fun findCamera(trackId: String): LocalVideoTrack? {
        val candidates = listOfNotNull(
            engine?.plugins?.get(FlutterWebRTCPlugin::class.java) as? FlutterWebRTCPlugin,
            FlutterWebRTCPlugin.sharedSingleton,
        ).distinct()
        if (candidates.isEmpty()) {
            lastFind = "video plugin missing"
            return null
        }
        var live = 0
        for (plugin in candidates) {
            if (!isRunning(plugin)) continue
            live++
            try {
                // A camera that was already open gives a "shared" track whose frames are
                // processed by the first track. Attach to that one, or nothing would change.
                val primary = primaryOf(plugin, trackId)
                val local = plugin.getLocalTrack(primary ?: trackId) as? LocalVideoTrack ?: continue
                shared = primary != null
                return local
            } catch (t: Throwable) {
                Log.w(TAG, "Plugin copy failed", t)
                lastFind = "error ${describe(t)}"
            }
        }
        if (live == 0) lastFind = "video plugin stopped (${candidates.size} copies)"
        else if (!lastFind.startsWith("error")) lastFind = "camera not found in $live copies"
        return null
    }

    private fun isRunning(plugin: FlutterWebRTCPlugin): Boolean = try {
        FlutterWebRTCPlugin::class.java.getDeclaredField("methodCallHandler")
            .apply { isAccessible = true }.get(plugin) != null
    } catch (_: Throwable) {
        true
    }
    private var shared = false
    private var lastAttach = "not started"

    private fun status(): Map<String, Any?> {
        val p = processor
        return mapOf(
            "attach" to lastAttach,
            "shared" to shared,
            "seen" to (p?.framesSeen ?: 0L),
            "drawn" to (p?.framesDrawn ?: 0L),
            "faces" to (p?.facesInView ?: 0),
            "error" to (p?.lastError ?: p?.trackerError),
            "skip" to p?.skipReason,
            "stopped" to (p?.isStopped ?: false),
            "ms" to (p?.averageMs?.toDouble() ?: 0.0),
        )
    }

    /** The first track of an already-open camera, when [trackId] is a shared copy of it. */
    private fun primaryOf(plugin: FlutterWebRTCPlugin, trackId: String): String? {
        return try {
            val handler = FlutterWebRTCPlugin::class.java.getDeclaredField("methodCallHandler")
                .apply { isAccessible = true }.get(plugin) ?: return null
            val gum = handler.javaClass.getDeclaredField("getUserMediaImpl")
                .apply { isAccessible = true }.get(handler) ?: return null
            val capturers = gum.javaClass.getDeclaredField("mVideoCapturers")
                .apply { isAccessible = true }.get(gum) as? Map<*, *> ?: return null
            val info = capturers[trackId] ?: return null
            info.javaClass.getDeclaredField("primaryTrackId")
                .apply { isAccessible = true }.get(info) as? String
        } catch (t: Throwable) {
            Log.w(TAG, "Could not check for a shared camera", t)
            null
        }
    }

    // ---------------------------------------------------------------- recording

    private var recorder: TivooRecorder? = null
    private var recordedTrack: VideoTrack? = null
    private var recordingPath: String? = null
    private val main = Handler(Looper.getMainLooper())

    /** "ok", or why recording couldn't start. */
    private fun startRecording(trackId: String, path: String, audio: Boolean, maxSide: Int): String {
        if (path.isEmpty()) return "no file path"
        if (recorder != null) return "already recording"
        return try {
            val local = findCamera(trackId) ?: return lastFind
            val video = local.track as? VideoTrack ?: return "not a video track"
            val next = TivooRecorder(path, audio, maxSide, EglUtils.getRootEglBaseContext())
            video.addSink(next)
            recorder = next
            recordedTrack = video
            recordingPath = path
            "ok"
        } catch (t: Throwable) {
            Log.w(TAG, "Could not start recording", t)
            "error ${describe(t)}"
        }
    }

    /** Finishes the file off the main thread, then answers with {ok, path, frames, error}. */
    private fun stopRecording(reply: (Map<String, Any?>) -> Unit) {
        val r = recorder
        if (r == null) {
            reply(mapOf("ok" to false, "error" to "not recording"))
            return
        }
        try {
            recordedTrack?.removeSink(r)
        } catch (_: Throwable) {
        }
        val path = recordingPath
        recorder = null
        recordedTrack = null
        recordingPath = null
        Thread {
            val ok = try {
                r.stop()
            } catch (t: Throwable) {
                Log.w(TAG, "Could not finish recording", t)
                false
            }
            val answer = mapOf("ok" to ok, "path" to path, "frames" to r.framesWritten, "error" to r.failure)
            main.post { reply(answer) }
        }.start()
    }

    private fun detach() {
        lastAttach = "waiting"
        val p = processor ?: return
        try {
            track?.removeProcessor(p)
        } catch (_: Throwable) {
        }
        p.release()
        processor = null
        track = null
    }
}
