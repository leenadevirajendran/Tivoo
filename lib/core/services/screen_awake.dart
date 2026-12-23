import 'package:wakelock_plus/wakelock_plus.dart';

/// Keeps the phone screen on while a live is open (hosting or watching).
///
/// Counted, so when one live screen opens another, closing the top one doesn't let
/// the screen sleep while the other is still showing. Elsewhere the phone sleeps as usual.
class ScreenAwake {
  ScreenAwake._();

  static int _holders = 0;

  static void acquire() {
    _holders++;
    if (_holders == 1) WakelockPlus.enable().catchError((_) {});
  }

  static void release() {
    if (_holders == 0) return;
    _holders--;
    if (_holders == 0) WakelockPlus.disable().catchError((_) {});
  }
}
