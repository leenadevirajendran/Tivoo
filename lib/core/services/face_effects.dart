import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../features/broadcast/domain/models/live_filter.dart';
import 'device_profile.dart';

/// Face stickers drawn on the host's face. The ids match the Android effects engine
/// (android/app/src/main/kotlin/com/example/tivoo/effects/StickerRenderer.kt).
enum FaceSticker {
  none('none', 'None', '🚫'),
  crown('crown', 'Crown', '👑'),
  bunny('bunny', 'Bunny', '🐰'),
  cat('cat', 'Cat', '🐱'),
  dog('dog', 'Puppy', '🐶'),
  halo('halo', 'Angel', '😇'),
  devil('devil', 'Devil', '😈'),
  flowers('flowers', 'Flowers', '🌸'),
  glasses('glasses', 'Shades', '🕶️'),
  hearts('hearts', 'Hearts', '💕');

  const FaceSticker(this.id, this.label, this.emoji);

  final String id;
  final String label;
  final String emoji;
}

/// The chosen effects: a face sticker, a beauty strength (0 = off, 1 = full) and a colour
/// filter with its strength. Frames ([LiveFilter.isFrame]) are not drawn by the engine.
@immutable
class FaceEffect {
  final FaceSticker sticker;
  final double beauty;
  final LiveFilter filter;
  final double filterStrength;

  const FaceEffect({
    this.sticker = FaceSticker.none,
    this.beauty = 0,
    this.filter = LiveFilter.none,
    this.filterStrength = 1,
  });

  static const FaceEffect off = FaceEffect();

  /// A colour filter the engine draws.
  bool get hasColor => filter.hasColor && filterStrength > 0.01;

  bool get isOn => hasFaceEffect || hasColor;

  /// A sticker or beauty (what the Effects button shows as on).
  bool get hasFaceEffect => sticker != FaceSticker.none || beauty > 0.01;

  FaceEffect copyWith({FaceSticker? sticker, double? beauty, LiveFilter? filter, double? filterStrength}) => FaceEffect(
        sticker: sticker ?? this.sticker,
        beauty: (beauty ?? this.beauty).clamp(0.0, 1.0),
        filter: filter ?? this.filter,
        filterStrength: (filterStrength ?? this.filterStrength).clamp(0.0, 1.0),
      );

  /// What the engine needs (sent over the channel).
  Map<String, Object?> toEngine({bool lowEnd = false}) => {
        'sticker': sticker.id,
        'beauty': beauty,
        'filter': filter.engineMatrix(filterStrength),
        'lowEnd': lowEnd,
      };

  @override
  bool operator ==(Object other) =>
      other is FaceEffect &&
      other.sticker == sticker &&
      other.beauty == beauty &&
      other.filter == filter &&
      other.filterStrength == filterStrength;

  @override
  int get hashCode => Object.hash(sticker, beauty, filter, filterStrength);
}

/// How a Post camera recording ended.
@immutable
class EngineRecording {
  final bool ok;
  final String? path;
  final int frames;
  final String? error;

  const EngineRecording({required this.ok, this.path, this.frames = 0, this.error});

  factory EngineRecording.fromMap(Map<Object?, Object?>? m) => EngineRecording(
        ok: m?['ok'] == true,
        path: m?['path']?.toString(),
        frames: (m?['frames'] as num?)?.toInt() ?? 0,
        error: m?['error']?.toString(),
      );
}

/// Talks to the Android effects engine, which draws beauty, stickers and colour filters into
/// the camera's video itself, so the preview, every viewer and recordings get the same picture.
/// On other platforms (or if the engine can't start) every call quietly does nothing.
class FaceEffects {
  FaceEffects._();

  static const MethodChannel _channel = MethodChannel('tivoo/face_effects');

  static bool get isSupported => !kIsWeb && Platform.isAndroid;

  /// Why the last [attach] failed (for the host's error message), or null.
  static String? lastError;

  /// Connects the engine to the camera track with this WebRTC id. Returns false if it couldn't.
  static Future<bool> attach(String trackId) async {
    if (!isSupported) return false;
    if (trackId.isEmpty) {
      lastError = 'no camera id';
      return false;
    }
    try {
      final result = await _channel.invokeMethod<Object?>('attach', {'trackId': trackId});
      final ok = result == 'ok' || result == true;
      lastError = ok ? null : (result?.toString() ?? 'no answer');
      return ok;
    } catch (e) {
      debugPrint('Face effects attach failed: $e');
      lastError = e.runtimeType.toString();
      return false;
    }
  }

  static Future<void> apply(FaceEffect effect) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setEffect', effect.toEngine(lowEnd: DeviceProfile.isLowEnd));
    } catch (e) {
      debugPrint('Face effects update failed: $e');
    }
  }

  /// One line about the engine, for the Effects panel: connected, frames drawn, face found
  /// or the last error. Null when there's nothing to report.
  static Future<String?> statusLine() async {
    if (!isSupported) return null;
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('status');
      if (m == null) return null;
      return describeStatus(m);
    } catch (e) {
      return 'Engine not available (${e.runtimeType})';
    }
  }

  /// Starts recording the camera track [trackId] (with the effects drawn in) to [path].
  /// Returns null when it started, or why it couldn't.
  static Future<String?> startRecording({
    required String trackId,
    required String path,
    bool audio = true,
    int maxSide = 1280,
  }) async {
    if (!isSupported) return 'not supported';
    try {
      final result = await _channel.invokeMethod<Object?>('startRecording', {
        'trackId': trackId,
        'path': path,
        'audio': audio,
        'maxSide': maxSide,
      });
      return result == 'ok' ? null : (result?.toString() ?? 'no answer');
    } catch (e) {
      return e.runtimeType.toString();
    }
  }

  /// Finishes the recording and says whether the file is good.
  static Future<EngineRecording> stopRecording() async {
    if (!isSupported) return const EngineRecording(ok: false, error: 'not supported');
    try {
      final m = await _channel.invokeMethod<Map<Object?, Object?>>('stopRecording');
      return EngineRecording.fromMap(m);
    } catch (e) {
      return EngineRecording(ok: false, error: e.runtimeType.toString());
    }
  }

  static Future<void> detach() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setEffect', FaceEffect.off.toEngine());
      await _channel.invokeMethod<void>('detach');
    } catch (_) {}
  }
}

/// Turns the engine's status into a short line for the host.
String describeStatus(Map<String, Object?> m) {
  final attach = m['attach']?.toString() ?? 'not started';
  // Closed after the last camera; it connects again when an effect is picked.
  if (attach == 'waiting') return 'Engine: ready';
  if (attach != 'ok') return 'Engine: not connected ($attach)';
  final seen = (m['seen'] as num?)?.toInt() ?? 0;
  final drawn = (m['drawn'] as num?)?.toInt() ?? 0;
  final faces = (m['faces'] as num?)?.toInt() ?? 0;
  final error = m['error']?.toString();
  final skip = m['skip']?.toString();
  final ms = (m['ms'] as num?)?.toDouble() ?? 0;
  final parts = <String>[
    if (m['shared'] == true) 'shared camera',
    if (seen == 0) 'no camera frames yet' else '$drawn of $seen frames drawn',
    if (faces > 0) '$faces face${faces == 1 ? '' : 's'} found',
    if (ms > 0) '${ms.toStringAsFixed(1)} ms a frame',
    if (m['stopped'] == true) 'stopped',
    if (skip != null && skip.isNotEmpty) 'skipped: $skip',
    if (error != null && error.isNotEmpty) 'error: $error',
  ];
  return 'Engine: ${parts.join(' · ')}';
}
