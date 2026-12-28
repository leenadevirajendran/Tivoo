package com.example.tivoo.effects

import android.util.Log
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.video.LocalVideoTrack
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * "tivoo/face_effects": Flutter attaches the effects to the live camera track, then picks
 * the sticker and beauty strength. See lib/core/services/face_effects.dart.
 */
object FaceEffectsChannel {
    private var track: LocalVideoTrack? = null
    private var processor: FaceEffectsProcessor? = null

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "tivoo/face_effects").setMethodCallHandler { call, result ->
            when (call.method) {
                "attach" -> result.success(attach(call.argument<String>("trackId") ?: ""))
                "detach" -> {
                    detach()
                    result.success(null)
                }
                "setEffect" -> {
                    FaceEffectsSettings.sticker = call.argument<String>("sticker") ?: "none"
                    FaceEffectsSettings.beauty =
                        (call.argument<Double>("beauty") ?: 0.0).toFloat().coerceIn(0f, 1f)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun attach(trackId: String): Boolean {
        if (trackId.isEmpty()) return false
        return try {
            val local = FlutterWebRTCPlugin.sharedSingleton?.getLocalTrack(trackId) as? LocalVideoTrack
                ?: return false
            if (local === track && processor != null) return true
            detach()
            val next = FaceEffectsProcessor()
            local.addProcessor(next)
            track = local
            processor = next
            true
        } catch (t: Throwable) {
            Log.w("TivooFaceEffects", "Could not attach to the camera", t)
            false
        }
    }

    private fun detach() {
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
