import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/widgets/custom_avatar.dart';
import '../../live_stream/data/live_api.dart' show LiveApiException;
import '../data/pk_api.dart';
import '../domain/pk_battle_models.dart';
import 'pk_host_link.dart';

/// "X invited you to a PK battle" with Accept / Decline and the 30-second countdown.
/// Closes by itself if the invite is cancelled or runs out.
class PkInviteDialog extends StatefulWidget {
  const PkInviteDialog({super.key, required this.invite, required this.myRoomId, required this.link});

  final PkBattle invite;
  final String myRoomId;
  final PkHostLink link;

  /// Returns the started battle if accepted, otherwise null.
  static Future<PkBattle?> show(
    BuildContext context, {
    required PkBattle invite,
    required String myRoomId,
    required PkHostLink link,
  }) {
    return showDialog<PkBattle>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PkInviteDialog(invite: invite, myRoomId: myRoomId, link: link),
    );
  }

  @override
  State<PkInviteDialog> createState() => _PkInviteDialogState();
}

class _PkInviteDialogState extends State<PkInviteDialog> {
  Timer? _ticker;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.link.inviteUpdates.addListener(_onUpdate);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_secondsLeft <= 0 && !_busy) {
        _close(null);
        return;
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    widget.link.inviteUpdates.removeListener(_onUpdate);
    _ticker?.cancel();
    super.dispose();
  }

  int get _secondsLeft {
    final expires = widget.invite.inviteExpiresAt;
    if (expires == null) return 30;
    return expires.difference(DateTime.now()).inSeconds.clamp(0, 30);
  }

  void _onUpdate() {
    final update = widget.link.inviteUpdates.value;
    if (update != null && update.battleId == widget.invite.id && update.status.isClosedInvite) _close(null);
  }

  void _close(PkBattle? result) {
    if (!mounted) return;
    _ticker?.cancel();
    Navigator.of(context).pop(result);
  }

  Future<void> _accept() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final battle = await PkApi.accept(widget.invite.id, roomId: widget.myRoomId);
      _close(battle);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is LiveApiException ? e.message : 'Could not start the battle.';
      });
    }
  }

  Future<void> _decline() async {
    _close(null);
    unawaited(PkApi.decline(widget.invite.id).then((_) {}, onError: (_) {}));
  }

  @override
  Widget build(BuildContext context) {
    final from = widget.invite.hostA;
    final minutes = widget.invite.durationSeconds ~/ 60;
    return Dialog(
      backgroundColor: const Color(0xFF16113A),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CustomAvatar(
              radius: 32,
              imageUrl: from.avatarUrl.isNotEmpty ? from.avatarUrl : null,
              fallbackText: from.displayName,
            ),
            const SizedBox(height: 12),
            Text(
              '${from.displayName} invited you to a PK battle',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              '$minutes minute battle · ${_secondsLeft}s to answer',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFFFB74D), fontSize: 12)),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : _decline,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Decline'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _busy ? null : _accept,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFF2D87),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Accept', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
