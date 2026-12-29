import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../../core/services/device_profile.dart';
import '../../../core/services/face_effects.dart';

/// Where a live video connection stands, for the "Connecting…" / "Reconnecting…" overlays.
enum LiveMediaStatus { idle, connecting, live, reconnecting, ended, failed }

/// Video quality for this phone. Older Android phones (below 10) send and decode less,
/// so they stay smooth instead of stuttering.
lk.VideoParameters get _captureParams =>
    DeviceProfile.isLowEnd ? lk.VideoParametersPresets.h540_169 : lk.VideoParametersPresets.h720_169;

lk.RoomOptions _roomOptions() => lk.RoomOptions(
      // Viewers only download the size their screen needs; the host stops sending layers nobody watches.
      adaptiveStream: true,
      dynacast: true,
      defaultCameraCaptureOptions: lk.CameraCaptureOptions(
        cameraPosition: lk.CameraPosition.front,
        params: _captureParams,
      ),
      defaultVideoPublishOptions: lk.VideoPublishOptions(
        // Three quality layers so slow viewers get a smaller stream instead of freezing.
        simulcast: !DeviceProfile.isLowEnd,
        degradationPreference: lk.DegradationPreference.maintainFramerate,
      ),
      defaultAudioCaptureOptions: const lk.AudioCaptureOptions(
        echoCancellation: true,
        noiseSuppression: true,
        autoGainControl: true,
      ),
    );

/// The host's side of a live: camera preview before going live, then publishing camera + mic.
class LiveHostMedia {
  lk.LocalVideoTrack? _camera;
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _listener;
  lk.CameraPosition _position = lk.CameraPosition.front;
  bool _torch = false;
  FaceEffect _effect = FaceEffect.off;

  final ValueNotifier<lk.LocalVideoTrack?> preview = ValueNotifier(null);
  final ValueNotifier<LiveMediaStatus> status = ValueNotifier(LiveMediaStatus.idle);

  bool get isFrontCamera => _position == lk.CameraPosition.front;
  bool get torchOn => _torch;
  FaceEffect get effect => _effect;

  bool _effectsAttached = false;

  /// True when the engine draws the colour filter into the video itself, so viewers (and
  /// the host's own preview) must not add it again.
  bool get colorInVideo => _effectsAttached && _effect.hasColor;

  /// Beauty, face stickers and the colour filter, drawn into the camera's video on the phone,
  /// so the preview and every viewer see them. Returns false when this phone can't draw them.
  Future<bool> setEffect(FaceEffect effect) async {
    _effect = effect;
    final attached = await _attachEffects();
    _effectsAttached = attached;
    await FaceEffects.apply(effect);
    return attached;
  }

  /// The effects engine works on one camera track; flipping the camera makes a new one.
  Future<bool> _attachEffects() async {
    final track = _camera;
    if (track == null) return false;
    return FaceEffects.attach(track.mediaStreamTrack.id ?? '');
  }

  /// Opens the camera for the preview. The same track is published later, so the camera
  /// isn't closed and reopened when the host taps Go Live.
  Future<void> startPreview() async {
    if (_camera != null) return;
    final track = await lk.LocalVideoTrack.createCameraTrack(
      lk.CameraCaptureOptions(cameraPosition: _position, params: _captureParams),
    );
    _camera = track;
    preview.value = track;
    if (_effect.isOn) await setEffect(_effect);
  }

  Future<void> flipCamera() async {
    final track = _camera;
    if (track == null) return;
    final next = isFrontCamera ? lk.CameraPosition.back : lk.CameraPosition.front;
    // Switch the lens on the same camera track. LiveKit's setCameraPosition rebuilds the
    // track and throws before the live is published (on the setup screen); this way works
    // before and during the live, and the effects stay attached to the same camera.
    await track.switchCamera('', fastSwitch: true);
    _position = next;
    final options = track.currentOptions;
    if (options is lk.CameraCaptureOptions) {
      // Keep LiveKit's own record right, so a reconnect reopens the camera in use.
      track.currentOptions = lk.CameraCaptureOptions(
        cameraPosition: next,
        maxFrameRate: options.maxFrameRate,
        params: options.params,
      );
    }
    _torch = false;
    if (_effect.isOn) await setEffect(_effect);
    // Rebuild the renderer so the mirror setting follows the camera.
    preview.value = null;
    preview.value = track;
  }

  /// A still picture from the camera (used as the live's cover when none was chosen).
  /// Returns null if this phone can't take one.
  Future<Uint8List?> captureFrame() async {
    final track = _camera;
    if (track == null) return null;
    try {
      final buffer = await track.mediaStreamTrack.captureFrame().timeout(const Duration(seconds: 3));
      final bytes = buffer.asUint8List();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  /// Turns the back-camera light on or off. Returns false when this camera has none.
  Future<bool> setTorch(bool on) async {
    final track = _camera;
    if (track == null) return false;
    try {
      final media = track.mediaStreamTrack;
      if (on && !await media.hasTorch()) return false;
      await media.setTorch(on);
      _torch = on;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Connects to LiveKit and starts sending camera and microphone.
  Future<void> goLive({required String url, required String token}) async {
    final camera = _camera;
    if (camera == null) throw StateError('Camera preview is not running');
    status.value = LiveMediaStatus.connecting;
    final room = lk.Room(roomOptions: _roomOptions());
    _room = room;
    _listener = room.createListener()
      ..on<lk.RoomReconnectingEvent>((_) => status.value = LiveMediaStatus.reconnecting)
      ..on<lk.RoomReconnectedEvent>((_) => status.value = LiveMediaStatus.live)
      ..on<lk.RoomDisconnectedEvent>((_) {
        if (status.value != LiveMediaStatus.ended) status.value = LiveMediaStatus.failed;
      });
    try {
      await room.connect(url, token);
      await room.localParticipant?.publishVideoTrack(camera);
      await room.localParticipant?.setMicrophoneEnabled(true);
      status.value = LiveMediaStatus.live;
    } catch (_) {
      status.value = LiveMediaStatus.failed;
      rethrow;
    }
  }

  Future<void> setMicrophoneEnabled(bool enabled) async {
    await _room?.localParticipant?.setMicrophoneEnabled(enabled);
  }

  /// While the app is in the background Android blocks the camera, so pause sending
  /// video (viewers see the host's paused frame) and resume when the app returns.
  Future<void> pauseVideo() async => _camera?.mute();
  Future<void> resumeVideo() async => _camera?.unmute();

  Future<void> dispose() async {
    status.value = LiveMediaStatus.ended;
    await _listener?.dispose();
    _listener = null;
    final room = _room;
    _room = null;
    await room?.disconnect();
    await room?.dispose();
    final camera = _camera;
    _camera = null;
    preview.value = null;
    _effectsAttached = false;
    await FaceEffects.detach();
    await camera?.stop();
    await camera?.dispose();
  }
}

/// A viewer's side of a live: watch-only connection that exposes the host's video.
class LiveViewerMedia {
  LiveViewerMedia({required this.hostIdentity});

  /// The host's user id: LiveKit identities are our user ids.
  final String hostIdentity;

  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _listener;

  final ValueNotifier<lk.VideoTrack?> hostVideo = ValueNotifier(null);
  final ValueNotifier<LiveMediaStatus> status = ValueNotifier(LiveMediaStatus.idle);

  Future<void> connect({required String url, required String token}) async {
    status.value = LiveMediaStatus.connecting;
    final room = lk.Room(roomOptions: _roomOptions());
    _room = room;
    _listener = room.createListener()
      ..on<lk.TrackSubscribedEvent>((event) {
        _pickHostVideo();
        // The host's sound arrived: make sure the phone is allowed to play it.
        if (event.track is lk.AudioTrack) unawaited(room.startAudio().catchError((_) {}));
      })
      ..on<lk.TrackUnsubscribedEvent>((event) => _pickHostVideo())
      ..on<lk.TrackMutedEvent>((event) => _pickHostVideo())
      ..on<lk.TrackUnmutedEvent>((event) => _pickHostVideo())
      ..on<lk.ParticipantDisconnectedEvent>((event) => _pickHostVideo())
      ..on<lk.RoomReconnectingEvent>((_) => status.value = LiveMediaStatus.reconnecting)
      ..on<lk.RoomReconnectedEvent>((_) {
        status.value = LiveMediaStatus.live;
        _pickHostVideo();
      })
      ..on<lk.RoomDisconnectedEvent>((_) {
        hostVideo.value = null;
        if (status.value != LiveMediaStatus.ended) status.value = LiveMediaStatus.failed;
      });
    try {
      // Play the host's sound on the loudspeaker (headphones still win when plugged in).
      try {
        await lk.AudioManager.instance.setSpeakerOutputPreferred(true);
      } catch (_) {}
      await room.connect(url, token);
      status.value = LiveMediaStatus.live;
      _pickHostVideo();
      // Some phones block sound until the user interacts; LiveKit retries when allowed.
      unawaited(room.startAudio().catchError((_) {}));
    } catch (_) {
      status.value = LiveMediaStatus.failed;
      rethrow;
    }
  }

  void _pickHostVideo() {
    final room = _room;
    if (room == null) return;
    lk.VideoTrack? found;
    for (final participant in room.remoteParticipants.values) {
      if (participant.identity != hostIdentity) continue;
      for (final pub in participant.videoTrackPublications) {
        final track = pub.track;
        if (track != null && pub.subscribed && !pub.muted) {
          found = track;
          break;
        }
      }
    }
    if (!identical(hostVideo.value, found)) hostVideo.value = found;
  }

  Future<void> dispose() async {
    status.value = LiveMediaStatus.ended;
    hostVideo.value = null;
    await _listener?.dispose();
    _listener = null;
    final room = _room;
    _room = null;
    await room?.disconnect();
    await room?.dispose();
  }
}
