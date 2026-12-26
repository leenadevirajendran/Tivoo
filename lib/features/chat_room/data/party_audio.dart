import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:permission_handler/permission_handler.dart';

/// Audio for one chat room: hears everyone on a seat, and sends your voice while you're
/// on a seat with your mic on.
///
/// The server decides who may speak. When the host approves you, it gives your LiveKit
/// connection permission to publish; [setMicWanted] waits for that permission, and asks
/// for a fresh pass through [refreshToken] if it doesn't arrive.
class PartyAudioSession {
  PartyAudioSession({required this.refreshToken});

  /// Gets a new LiveKit pass from the server (url, token).
  final Future<({String url, String token})> Function() refreshToken;

  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _listener;
  bool _micWanted = false;
  bool _soundMuted = false;
  bool _disposed = false;
  Timer? _permissionWait;

  /// User ids talking right now (LiveKit identities are our user ids).
  final ValueNotifier<Set<String>> speaking = ValueNotifier(const {});

  /// False while (re)connecting or after the connection was lost.
  final ValueNotifier<bool> connected = ValueNotifier(false);

  /// Shown once when the phone blocks the microphone.
  final ValueNotifier<String?> problem = ValueNotifier(null);

  Future<void> connect({required String url, required String token}) async {
    await _closeRoom();
    if (_disposed) return;
    final room = lk.Room(
      roomOptions: const lk.RoomOptions(
        defaultAudioCaptureOptions: lk.AudioCaptureOptions(
          echoCancellation: true,
          noiseSuppression: true,
          autoGainControl: true,
          // Cuts low rumble (fans, traffic, handling noise) below the voice range.
          highPassFilter: true,
          voiceIsolation: true,
          typingNoiseDetection: true,
        ),
        defaultAudioPublishOptions: lk.AudioPublishOptions(
          // Clear, full voice (the default is a lower speech bitrate), sent ahead of
          // other traffic when the network is busy.
          encoding: lk.AudioEncoding(
            maxBitrate: 64000,
            bitratePriority: lk.Priority.high,
            networkPriority: lk.Priority.high,
          ),
          // Keep sending during short pauses so the start of each word isn't clipped.
          dtx: false,
          // Extra copies of each packet so small network losses don't cause gaps.
          red: true,
        ),
      ),
    );
    _room = room;
    _listener = room.createListener()
      ..on<lk.ActiveSpeakersChangedEvent>((e) {
        speaking.value = {for (final p in e.speakers) p.identity};
      })
      ..on<lk.TrackSubscribedEvent>((e) {
        if (e.track is! lk.AudioTrack) return;
        if (_soundMuted) {
          unawaited(e.publication.disable());
        } else {
          unawaited(room.startAudio().catchError((_) {}));
        }
      })
      ..on<lk.ParticipantPermissionsUpdatedEvent>((e) {
        if (e.participant is lk.LocalParticipant) unawaited(_applyMic());
      })
      ..on<lk.RoomReconnectingEvent>((_) => connected.value = false)
      ..on<lk.RoomReconnectedEvent>((_) {
        connected.value = true;
        unawaited(_applyMic());
      })
      ..on<lk.RoomDisconnectedEvent>((_) {
        connected.value = false;
        speaking.value = const {};
      });
    try {
      await lk.AudioManager.instance.setSpeakerOutputPreferred(true);
    } catch (_) {}
    await room.connect(url, token);
    if (_disposed) return;
    connected.value = true;
    unawaited(room.startAudio().catchError((_) {}));
    await _applyMic();
  }

  /// Send your voice or stop. Follows your seat: true only while you're seated with mic on.
  Future<void> setMicWanted(bool wanted) async {
    _micWanted = wanted;
    await _applyMic();
  }

  Future<void> _applyMic() async {
    final local = _room?.localParticipant;
    if (local == null || _disposed) return;
    if (!_micWanted) {
      _permissionWait?.cancel();
      try {
        await local.setMicrophoneEnabled(false);
      } catch (_) {}
      return;
    }
    if (!local.permissions.canPublish) {
      // Approved a moment ago: the server's permission change is on its way.
      _permissionWait ??= Timer(const Duration(seconds: 4), () async {
        _permissionWait = null;
        if (_disposed || !_micWanted) return;
        if (_room?.localParticipant?.permissions.canPublish == true) return;
        try {
          final pass = await refreshToken();
          await connect(url: pass.url, token: pass.token);
        } catch (_) {}
      });
      return;
    }
    _permissionWait?.cancel();
    _permissionWait = null;
    final status = await Permission.microphone.request();
    if (!status.isGranted) {
      problem.value = 'Allow microphone access in Settings to speak.';
      return;
    }
    try {
      await local.setMicrophoneEnabled(true);
    } catch (e) {
      debugPrint('PartyAudioSession mic: $e');
    }
  }

  /// Stop or resume hearing the room (your own mic is not affected).
  Future<void> setSoundMuted(bool muted) async {
    _soundMuted = muted;
    final room = _room;
    if (room == null) return;
    for (final p in room.remoteParticipants.values) {
      for (final pub in p.audioTrackPublications) {
        try {
          muted ? await pub.disable() : await pub.enable();
        } catch (_) {}
      }
    }
  }

  Future<void> _closeRoom() async {
    _permissionWait?.cancel();
    _permissionWait = null;
    await _listener?.dispose();
    _listener = null;
    final room = _room;
    _room = null;
    if (room != null) {
      try {
        await room.disconnect();
      } catch (_) {}
      await room.dispose();
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await _closeRoom();
    connected.value = false;
    speaking.value = const {};
  }
}
