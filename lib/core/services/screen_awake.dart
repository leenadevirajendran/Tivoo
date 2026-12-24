import 'package:flutter/foundation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'reel_video_manager.dart';

/// While a live is open (hosting or watching, PK battle, chat room): keeps the phone screen on,
/// and keeps reels paused so their sound never plays over the live.
///
/// Counted, so when one live screen opens another, closing the top one doesn't let
/// the screen sleep (or reels play) while the other is still showing.
class ScreenAwake {
  ScreenAwake._();

  static int _holders = 0;

  /// True while any live screen is open. Reel players check it before playing.
  static final ValueNotifier<bool> liveOpen = ValueNotifier(false);

  static void acquire() {
    _holders++;
    if (_holders == 1) {
      liveOpen.value = true;
      ReelVideoManager.instance.pauseAll();
      WakelockPlus.enable().catchError((_) {});
    }
  }

  static void release() {
    if (_holders == 0) return;
    _holders--;
    if (_holders == 0) {
      liveOpen.value = false;
      WakelockPlus.disable().catchError((_) {});
    }
  }
}
