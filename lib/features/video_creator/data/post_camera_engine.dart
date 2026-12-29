import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:path_provider/path_provider.dart';

import '../../../core/services/device_profile.dart';
import '../../../core/services/face_effects.dart';

/// The Post camera on Android: the same camera and effects engine as Live, so the filter,
/// beauty and face stickers seen in the preview are drawn into the recorded video.
///
/// Other platforms (or if this can't start) keep using the camera plugin.
class PostCameraEngine {
  lk.LocalVideoTrack? _track;
  lk.CameraPosition _position = lk.CameraPosition.front;
  FaceEffect _effect = FaceEffect.off;
  bool _attached = false;
  bool _recording = false;

  /// The camera track to show; null while closed.
  final ValueNotifier<lk.LocalVideoTrack?> preview = ValueNotifier(null);

  static bool get isSupported => FaceEffects.isSupported;

  bool get isFrontCamera => _position == lk.CameraPosition.front;
  bool get isRunning => _track != null;
  bool get isRecording => _recording;
  FaceEffect get effect => _effect;

  /// True when the engine draws the effects (so the screen must not add its own colour layer).
  bool get effectsInVideo => _attached;

  static lk.VideoParameters get _params =>
      DeviceProfile.isLowEnd ? lk.VideoParametersPresets.h540_169 : lk.VideoParametersPresets.h720_169;

  /// Longest side of the recorded video.
  static int get _recordSide => DeviceProfile.isLowEnd ? 960 : 1280;

  Future<void> start() async {
    if (_track != null) return;
    final track = await lk.LocalVideoTrack.createCameraTrack(
      lk.CameraCaptureOptions(cameraPosition: _position, params: _params),
    );
    _track = track;
    preview.value = track;
    await setEffect(_effect);
  }

  /// Picks the filter, beauty and sticker. Returns false when the engine couldn't attach.
  Future<bool> setEffect(FaceEffect effect) async {
    _effect = effect;
    final track = _track;
    if (track == null) return false;
    _attached = await FaceEffects.attach(track.mediaStreamTrack.id ?? '');
    await FaceEffects.apply(effect);
    return _attached;
  }

  Future<void> flip() async {
    final track = _track;
    if (track == null || _recording) return;
    final next = isFrontCamera ? lk.CameraPosition.back : lk.CameraPosition.front;
    await track.switchCamera('', fastSwitch: true);
    _position = next;
    await setEffect(_effect);
    // Rebuild the renderer so the mirror setting follows the camera.
    preview.value = null;
    preview.value = track;
  }

  Future<bool> setTorch(bool on) async {
    final track = _track;
    if (track == null) return false;
    try {
      final media = track.mediaStreamTrack;
      if (on && !await media.hasTorch()) return false;
      await media.setTorch(on);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Starts recording. Returns null when it started, or why it couldn't.
  Future<String?> startRecording() async {
    final track = _track;
    if (track == null) return 'camera not open';
    if (_recording) return null;
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/tivoo_post_${DateTime.now().millisecondsSinceEpoch}.mp4';
    final error = await FaceEffects.startRecording(
      trackId: track.mediaStreamTrack.id ?? '',
      path: path,
      maxSide: _recordSide,
    );
    _recording = error == null;
    return error;
  }

  /// Stops recording and returns the video file, or null if nothing usable was recorded.
  Future<File?> stopRecording() async {
    if (!_recording) return null;
    _recording = false;
    final result = await FaceEffects.stopRecording();
    final path = result.path;
    if (!result.ok || path == null) {
      debugPrint('Post recording failed: ${result.error} (${result.frames} frames)');
      return null;
    }
    final file = File(path);
    return file.existsSync() && file.lengthSync() > 0 ? file : null;
  }

  /// Closes the camera (leaving the screen or going to the background). Effects choices stay.
  Future<void> stop() async {
    if (_recording) await stopRecording();
    final track = _track;
    _track = null;
    _attached = false;
    preview.value = null;
    await FaceEffects.detach();
    await track?.stop();
    await track?.dispose();
  }

  Future<void> dispose() async {
    await stop();
    preview.dispose();
  }
}
