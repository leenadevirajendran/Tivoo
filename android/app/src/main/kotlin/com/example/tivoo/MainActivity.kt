package com.example.tivoo

import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.example.tivoo.effects.FaceEffectsChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Lets the app pick the video renderer that is smooth on this Android version.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tivoo/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "androidSdkInt" -> result.success(Build.VERSION.SDK_INT)
                    else -> result.notImplemented()
                }
            }
        // Beauty and face stickers drawn into the live camera's video.
        FaceEffectsChannel.register(flutterEngine.dartExecutor.binaryMessenger)
    }
}
