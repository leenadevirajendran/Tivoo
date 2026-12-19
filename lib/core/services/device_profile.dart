import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What this phone can handle, read once at startup.
class DeviceProfile {
  DeviceProfile._();

  static const _channel = MethodChannel('tivoo/device');

  /// Android API level, or 0 when unknown (not Android, tests, or the call failed).
  static int androidSdk = 0;

  static Future<void> init() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      androidSdk = await _channel
              .invokeMethod<int>('androidSdkInt')
              .timeout(const Duration(seconds: 2)) ??
          0;
    } catch (_) {
      androidSdk = 0;
    }
  }

  /// Android 9 and older (or unknown) need the native video surface: the Flutter texture path
  /// shows black frames on some of their GPUs. Newer phones use the texture path, which scrolls
  /// smoothly and never draws over other screens.
  static bool get needsNativeVideoSurface =>
      !kIsWeb && Platform.isAndroid && (androidSdk == 0 || androidSdk < 29);

  /// Older or low-power phones: skip effects that cost a lot per frame.
  static bool get isLowEnd => !kIsWeb && Platform.isAndroid && androidSdk > 0 && androidSdk < 29;
}
