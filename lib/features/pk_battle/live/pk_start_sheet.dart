import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/custom_avatar.dart';
import '../../home/domain/models/live_stream_card_model.dart';
import '../../home/presentation/controllers/home_controller.dart';
import '../../live_stream/data/live_api.dart' show LiveApiException;
import '../../live_stream/presentation/controllers/live_stream_controller.dart';
import '../data/pk_api.dart';
import '../domain/pk_battle_models.dart';
import 'pk_host_link.dart';

/// Someone to invite: the host of a live that's on now.
class PkOpponentChoice {
  const PkOpponentChoice({required this.userId, required this.name, this.avatarUrl, this.roomId});

  final String userId;
  final String name;
  final String? avatarUrl;
  final String? roomId;
}

enum _Mode { menu, searching, waiting }

/// Host's PK sheet: pick 3/5/10 minutes, then a random match or an invite to a live friend.
/// Closes by itself when the battle starts (the live screen then splits in two).
class PkStartSheet extends ConsumerStatefulWidget {
  const PkStartSheet({
    super.key,
    required this.myRoomId,
    required this.myUserId,
    required this.link,
    this.rematchWith,
    this.initialDuration = kPkDefaultDuration,
  });

  final String myRoomId;
  final String myUserId;
  final PkHostLink link;

  /// Set for a rematch: the invite goes out as soon as the sheet opens.
  final PkOpponentChoice? rematchWith;
  final int initialDuration;

  static Future<void> show(
    BuildContext context, {
    required String myRoomId,
    required String myUserId,
    required PkHostLink link,
    PkOpponentChoice? rematchWith,
    int initialDuration = kPkDefaultDuration,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PkStartSheet(
        myRoomId: myRoomId,
        myUserId: myUserId,
        link: link,
        rematchWith: rematchWith,
        initialDuration: initialDuration,
      ),
    );
  }

  @override
  ConsumerState<PkStartSheet> createState() => _PkStartSheetState();
}

class _PkStartSheetState extends ConsumerState<PkStartSheet> {
  _Mode _mode = _Mode.menu;
  late int _duration = widget.initialDuration;
  String? _message;
  bool _busy = false;

  // Random match
  Timer? _queueTimer;
  DateTime? _searchStarted;

  // Invite
  PkBattle? _invite;
  PkOpponentChoice? _invitee;

  Timer? _ticker;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    widget.link.inviteUpdates.addListener(_onInviteUpdate);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final invite = _invite;
      if (_mode == _Mode.waiting && invite?.inviteExpiresAt != null &&
          DateTime.now().isAfter(invite!.inviteExpiresAt!.add(const Duration(seconds: 3)))) {
        // The server expires it too; this just stops waiting if that message is missed.
        _backToMenu('${_invitee?.name ?? 'They'} didn\'t answer');
        return;
      }
      setState(() {});
    });
    unawaited(ref.read(homeControllerProvider.notifier).fetchLiveRooms());
    final rematch = widget.rematchWith;
    if (rematch != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _sendInvite(rematch));
    }
  }

  @override
  void dispose() {
    widget.link.inviteUpdates.removeListener(_onInviteUpdate);
    _ticker?.cancel();
    _queueTimer?.cancel();
    // Closing the sheet stops searching, and withdraws an unanswered invite.
    if (!_started) {
      if (_mode == _Mode.searching) unawaited(PkApi.leaveQueue().catchError((_) {}));
      final invite = _invite;
      if (_mode == _Mode.waiting && invite != null) {
        unawaited(PkApi.decline(invite.id).then((_) {}, onError: (_) {}));
      }
    }
    super.dispose();
  }

  void _onInviteUpdate() {
    final update = widget.link.inviteUpdates.value;
    final invite = _invite;
    if (!mounted || update == null || invite == null || update.battleId != invite.id) return;
    final name = _invitee?.name ?? 'They';
    switch (update.status) {
      case PkBattleStatus.declined:
        _backToMenu('$name declined');
      case PkBattleStatus.expired:
        _backToMenu('$name didn\'t answer');
      case PkBattleStatus.cancelled:
        _backToMenu('The invite was cancelled');
      default:
        break;
    }
  }

  void _backToMenu(String? message) {
    _queueTimer?.cancel();
    setState(() {
      _mode = _Mode.menu;
      _invite = null;
      _invitee = null;
      _message = message;
      _busy = false;
    });
  }

  void _showError(Object e) {
    final text = e is LiveApiException ? e.message : 'Something went wrong. Please try again.';
    setState(() {
      _message = text;
      _busy = false;
    });
  }

  // ── Random match ──────────────────────────────────────────────────────────

  Future<void> _startSearch() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final ok = await _joinQueue();
    if (!mounted || !ok) return;
    setState(() {
      _mode = _Mode.searching;
      _busy = false;
      _searchStarted = DateTime.now();
    });
    // Tell the server every 25 s that we're still searching (it drops silent searches).
    _queueTimer = Timer.periodic(const Duration(seconds: 25), (_) => _joinQueue());
  }

  Future<bool> _joinQueue() async {
    try {
      final result = await PkApi.joinQueue(roomId: widget.myRoomId, durationSeconds: _duration);
      final battle = result.battle;
      if (result.matched && battle != null) _onStarted(battle);
      return true;
    } catch (e) {
      if (mounted) {
        _queueTimer?.cancel();
        setState(() => _mode = _Mode.menu);
        _showError(e);
      }
      return false;
    }
  }

  Future<void> _cancelSearch() async {
    _queueTimer?.cancel();
    unawaited(PkApi.leaveQueue().catchError((_) {}));
    _backToMenu(null);
  }

  // ── Invite ────────────────────────────────────────────────────────────────

  Future<void> _sendInvite(PkOpponentChoice who) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final invite = await PkApi.invite(
        opponentUserId: who.userId,
        roomId: widget.myRoomId,
        opponentRoomId: who.roomId,
        durationSeconds: _duration,
      );
      if (!mounted) return;
      setState(() {
        _invite = invite;
        _invitee = who;
        _mode = _Mode.waiting;
        _busy = false;
      });
    } catch (e) {
      if (mounted) _showError(e);
    }
  }

  Future<void> _cancelInvite() async {
    final invite = _invite;
    _backToMenu(null);
    if (invite != null) unawaited(PkApi.decline(invite.id).then((_) {}, onError: (_) {}));
  }

  void _onStarted(PkBattle battle) {
    if (_started || !mounted) return;
    _started = true;
    _queueTimer?.cancel();
    unawaited(ref.read(liveStreamControllerProvider(widget.myRoomId).notifier).refreshPkBattle(battle.id));
    Navigator.of(context).maybePop();
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // The battle started (invite accepted or random match found): close.
    ref.listen<PkBattle?>(
      liveStreamControllerProvider(widget.myRoomId).select((s) => s.pkBattle),
      (_, battle) {
        if (battle != null && battle.isActive) _onStarted(battle);
      },
    );

    final bottom = MediaQuery.paddingOf(context).bottom;
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.78),
      padding: EdgeInsets.fromLTRB(18, 10, 18, 16 + bottom),
      decoration: const BoxDecoration(
        color: Color(0xFF15102F),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'PK Battle',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          Text(
            'Gifts from viewers are your points. Highest score wins.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
          ),
          const SizedBox(height: 14),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _message!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFFFB74D), fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ...switch (_mode) {
            _Mode.menu => _menu(),
            _Mode.searching => _searching(),
            _Mode.waiting => _waiting(),
          },
        ],
      ),
    );
  }

  List<Widget> _menu() {
    final streams = ref.watch(homeControllerProvider).allStreams;
    final choices = streams
        .where((s) => s.isLive && s.userId != null && s.userId != widget.myUserId && s.id != widget.myRoomId)
        .toList();
    return [
      Row(
        children: [
          for (final seconds in kPkDurations) ...[
            Expanded(child: _durationChip(seconds)),
            if (seconds != kPkDurations.last) const SizedBox(width: 8),
          ],
        ],
      ),
      const SizedBox(height: 14),
      ElevatedButton.icon(
        onPressed: _busy ? null : _startSearch,
        icon: const Icon(Icons.shuffle_rounded),
        label: const Text('Random match', style: TextStyle(fontWeight: FontWeight.w800)),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFFFF2D87),
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
      const SizedBox(height: 16),
      Text(
        'Invite someone who is live',
        style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      if (choices.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Text(
            'Nobody else is live right now. Try a random match.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 12),
          ),
        )
      else
        Flexible(
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: choices.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (_, i) => _liveRow(choices[i]),
          ),
        ),
    ];
  }

  Widget _durationChip(int seconds) {
    final selected = _duration == seconds;
    return GestureDetector(
      onTap: _busy ? null : () => setState(() => _duration = seconds),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF7B2FF7) : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? Colors.white54 : Colors.white12),
        ),
        child: Text(
          '${seconds ~/ 60} min',
          style: TextStyle(color: Colors.white, fontWeight: selected ? FontWeight.w800 : FontWeight.w600),
        ),
      ),
    );
  }

  Widget _liveRow(LiveStreamCardModel s) {
    final inPk = s.pkBattleId != null;
    final who = PkOpponentChoice(
      userId: s.userId!,
      name: s.streamerName,
      avatarUrl: s.streamerAvatarUrl,
      roomId: s.id,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          CustomAvatar(radius: 18, imageUrl: s.streamerAvatarUrl, fallbackText: s.streamerName),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.streamerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                ),
                Text(
                  inPk ? 'In a PK battle' : '${s.viewersCount} watching',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 11),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _busy || inPk ? null : () => _sendInvite(who),
            style: TextButton.styleFrom(
              backgroundColor: inPk ? Colors.white10 : const Color(0xFF2E9BFF),
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white38,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Invite', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  List<Widget> _searching() {
    final waited = _searchStarted == null ? 0 : DateTime.now().difference(_searchStarted!).inSeconds;
    return [
      const SizedBox(height: 10),
      const Center(
        child: SizedBox(
          width: 54,
          height: 54,
          child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFFFF2D87)),
        ),
      ),
      const SizedBox(height: 14),
      Text(
        'Finding an opponent… ${waited}s',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 4),
      Text(
        '${_duration ~/ 60} minute battle. You can keep streaming while you wait.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 12),
      ),
      const SizedBox(height: 16),
      OutlinedButton(
        onPressed: _cancelSearch,
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: Colors.white38),
          minimumSize: const Size.fromHeight(44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        child: const Text('Cancel'),
      ),
    ];
  }

  List<Widget> _waiting() {
    final expires = _invite?.inviteExpiresAt;
    final left = expires == null ? 30 : expires.difference(DateTime.now()).inSeconds.clamp(0, 30);
    final who = _invitee;
    return [
      const SizedBox(height: 6),
      Center(
        child: CustomAvatar(
          radius: 30,
          imageUrl: who?.avatarUrl,
          fallbackText: who?.name ?? '',
        ),
      ),
      const SizedBox(height: 12),
      Text(
        'Waiting for ${who?.name ?? 'them'} to accept…',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 4),
      Text(
        '${left}s left to answer',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 12),
      ),
      const SizedBox(height: 16),
      OutlinedButton(
        onPressed: _cancelInvite,
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: Colors.white38),
          minimumSize: const Size.fromHeight(44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        child: const Text('Cancel invite'),
      ),
    ];
  }
}
