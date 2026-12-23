import 'package:flutter/foundation.dart';

import '../../../core/services/session_storage.dart';
import '../../../core/services/tivoo_websocket_service.dart';
import '../domain/pk_battle_models.dart';

/// The host's own connection while live, for PK messages meant only for them:
/// an incoming invite (`pk_challenge`) and answers to invites (`pk_invite_updated`).
class PkHostLink {
  PkHostLink({required this.onChallenge});

  /// Another host invited you.
  final ValueChanged<PkBattle> onChallenge;

  /// Latest "invite no longer waiting" message (declined, cancelled or expired).
  final ValueNotifier<PkInviteUpdate?> inviteUpdates = ValueNotifier(null);

  TivooWebSocketClient? _socket;
  bool _disposed = false;

  Future<void> connect() async {
    final token = await SessionStorage.getAccessToken();
    if (_disposed || token == null || token.isEmpty) return;
    _socket = TivooWebSocketClient(
      path: '/ws/dm',
      token: token,
      onEvent: (event, data) {
        if (_disposed || data is! Map<String, dynamic>) return;
        if (event == 'pk_challenge') {
          onChallenge(PkBattle.fromJson(data));
        } else if (event == 'pk_invite_updated') {
          inviteUpdates.value = PkInviteUpdate.fromJson(data);
        }
      },
    );
  }

  void dispose() {
    _disposed = true;
    _socket?.dispose();
    _socket = null;
    inviteUpdates.dispose();
  }
}
