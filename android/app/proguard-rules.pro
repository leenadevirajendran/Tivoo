# Google ML Kit face detection (live face effects). Its parts are found by name at run time,
# which the release shrinker (R8 full mode) would otherwise remove or rename.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_face.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_face_bundled.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_common.** { *; }
-keep class com.google.android.gms.vision.** { *; }
-keep class com.google.firebase.components.** { *; }
-keepclassmembers class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }

# Tivoo's effects engine and the WebRTC classes it extends.
-keep class com.example.tivoo.effects.** { *; }
-keep class org.webrtc.TivooBeautyDrawer { *; }
