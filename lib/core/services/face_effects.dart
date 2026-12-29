import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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

/// The host's chosen effects: a face sticker and a beauty strength (0 = off, 1 = full).
@immutable
class FaceEffect {
  final FaceSticker sticker;
  final double beauty;

  const FaceEffect({this.sticker = FaceSticker.none, this.beauty = 0});

  static const FaceEffect off = FaceEffect();

  bool get isOn => sticker != FaceSticker.none || beauty > 0.01;

  FaceEffect copyWith({FaceSticker? sticker, double? beauty}) =>
      FaceEffect(sticker: sticker ?? this.sticker, beauty: (beauty ?? this.beauty).clamp(0.0, 1.0));

  @override
  bool operator ==(Object other) =>
      other is FaceEffect && other.sticker == sticker && other.beauty == beauty;

  @override
  int get hashCode => Object.hash(sticker, beauty);
}

/// Talks to the Android effects engine, which draws beauty and stickers into the camera's
/// video itself, so the host's preview and every viewer see the same picture.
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
      await _channel.invokeMethod<void>('setEffect', {
        'sticker': effect.sticker.id,
        'beauty': effect.beauty,
      });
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

  static Future<void> detach() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('setEffect', {'sticker': 'none', 'beauty': 0.0});
      await _channel.invokeMethod<void>('detach');
    } catch (_) {}
  }
}

/// Turns the engine's status into a short line for the host.
String describeStatus(Map<String, Object?> m) {
  final attach = m['attach']?.toString() ?? 'not started';
  if (attach != 'ok') return 'Engine: not connected ($attach)';
  final seen = (m['seen'] as num?)?.toInt() ?? 0;
  final drawn = (m['drawn'] as num?)?.toInt() ?? 0;
  final faces = (m['faces'] as num?)?.toInt() ?? 0;
  final error = m['error']?.toString();
  final skip = m['skip']?.toString();
  final parts = <String>[
    if (m['shared'] == true) 'shared camera',
    if (seen == 0) 'no camera frames yet' else '$drawn of $seen frames drawn',
    if (faces > 0) '$faces face${faces == 1 ? '' : 's'} found',
    if (m['stopped'] == true) 'stopped',
    if (skip != null && skip.isNotEmpty) 'skipped: $skip',
    if (error != null && error.isNotEmpty) 'error: $error',
  ];
  return 'Engine: ${parts.join(' · ')}';
}
