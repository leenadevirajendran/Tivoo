import 'dart:async';

import 'package:flutter/material.dart';

import '../core/pk_models.dart' show PkGifter;
import '../domain/pk_battle_models.dart';
import '../stage/pk_score_bar.dart';
import '../stage/pk_top_gifters.dart';

/// The PK split screen inside a live: this live's host on the left, the opponent on the right,
/// the server's timer and score, top gifters per side, and the result when it ends.
///
/// Used by both the host's Go Live screen and the viewer's live screen. It fills the screen
/// behind the live's normal top bar, comments and buttons.
class PkLiveStage extends StatefulWidget {
  const PkLiveStage({
    super.key,
    required this.battle,
    required this.myRoomId,
    required this.leftVideo,
    required this.rightVideo,
    this.onSideTap,
    this.onSwitchSide,
    this.onEndEarly,
    this.onRematch,
    this.onCloseResult,
  });

  final PkBattle battle;

  /// The live this phone is in; its host is shown on the left.
  final String myRoomId;
  final Widget leftVideo;
  final Widget rightVideo;

  /// Viewers: tap the left side (the host you're watching) to send them a gift.
  final ValueChanged<PkSide>? onSideTap;

  /// Viewers: tap the right side to switch to the opponent's live, so they become the left side
  /// and your gifts and comments go to them.
  final ValueChanged<PkSide>? onSwitchSide;

  /// Host only: end the battle before the timer runs out.
  final VoidCallback? onEndEarly;

  /// Host only, on the result: offer the same opponent another round.
  final VoidCallback? onRematch;

  /// Host only, on the result: go back to the normal live now.
  final VoidCallback? onCloseResult;

  /// Where the split videos start, below the live's top bar.
  static double splitTop(BuildContext context) => MediaQuery.paddingOf(context).top + 64;

  static double splitHeight(double width) => width * 0.66;

  @override
  State<PkLiveStage> createState() => _PkLiveStageState();
}

class _PkLiveStageState extends State<PkLiveStage> {
  Timer? _ticker;

  static const _pink = Color(0xFFFF2D87);
  static const _blue = Color(0xFF2E9BFF);

  @override
  void initState() {
    super.initState();
    // Redraw every second for the clock and the result countdown.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  PkSide get _left => widget.battle.sideForRoom(widget.myRoomId) ?? widget.battle.hostA;
  PkSide get _right => widget.battle.opponentOfRoom(widget.myRoomId) ?? widget.battle.hostB;

  static String _clock(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  List<PkGifter> _gifters(PkSide side) =>
      side.topGifters.map((g) => PkGifter(name: g.displayName, avatar: g.avatarUrl, total: g.points)).toList();

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final top = PkLiveStage.splitTop(context);
    final height = PkLiveStage.splitHeight(width);
    final battle = widget.battle;

    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF1A0F3D), Color(0xFF0B0820), Color(0xFF070514)],
            ),
          ),
        ),
        Positioned(
          top: top,
          left: 0,
          right: 0,
          height: height,
          child: Row(
            children: [
              Expanded(child: _half(_left, widget.leftVideo, _pink, isLeft: true)),
              Container(width: 2, color: Colors.white.withValues(alpha: 0.85)),
              Expanded(child: _half(_right, widget.rightVideo, _blue, isLeft: false)),
            ],
          ),
        ),
        // VS badge in the middle of the split.
        Positioned(
          top: top + height / 2 - 20,
          left: width / 2 - 20,
          child: const IgnorePointer(child: _VsBadge()),
        ),
        // Timer (or "Result") above the split.
        Positioned(
          top: top - 2,
          left: 0,
          right: 0,
          child: Center(child: _timerChip(battle)),
        ),
        Positioned(
          top: top + height + 6,
          left: 0,
          right: 0,
          child: Column(
            children: [
              PkScoreBar(leftScore: _left.score, rightScore: _right.score),
              if (_left.topGifters.isNotEmpty || _right.topGifters.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: PkTopGiftersRow(
                    left: _gifters(_left),
                    right: _gifters(_right),
                    maxPerSide: 3,
                    onGifterTap: (_) {},
                  ),
                ),
            ],
          ),
        ),
        if (battle.isEnded)
          Positioned(
            top: top + height / 2 + 28,
            left: 24,
            right: 24,
            child: _resultPanel(battle),
          ),
      ],
    );
  }

  Widget _half(PkSide side, Widget video, Color color, {required bool isLeft}) {
    final battle = widget.battle;
    String? badge;
    if (battle.isEnded) {
      badge = battle.isDraw ? 'DRAW' : (battle.winnerId == side.id ? 'WIN' : 'LOSE');
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: !battle.isActive
          ? null
          : isLeft
              ? (widget.onSideTap == null ? null : () => widget.onSideTap!(side))
              : (widget.onSwitchSide == null ? null : () => widget.onSwitchSide!(side)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRect(child: video),
          // Name tag at the bottom of each half.
          Positioned(
            left: isLeft ? 8 : null,
            right: isLeft ? null : 8,
            bottom: 8,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 140),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                side.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          if (battle.isActive && isLeft && widget.onSideTap != null)
            Positioned(
              left: 8,
              top: 8,
              child: _chip('🎁 Tap to gift', Colors.black.withValues(alpha: 0.45)),
            ),
          if (battle.isActive && !isLeft && widget.onSwitchSide != null)
            Positioned(
              right: 8,
              top: 8,
              child: _chip('⇄ Watch', Colors.black.withValues(alpha: 0.45)),
            ),
          if (badge != null)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: badge == 'LOSE' ? 0.45 : 0.2),
                child: Center(child: _ResultBadge(label: badge)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _chip(String text, Color background) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
      );

  Widget _timerChip(PkBattle battle) {
    final isHost = widget.onEndEarly != null;
    final label = battle.isEnded ? 'RESULT' : 'PK  ${_clock(battle.remaining() + const Duration(milliseconds: 999))}';
    final urgent = battle.isActive && battle.remaining() <= const Duration(seconds: 10);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: urgent
                  ? const [Color(0xFFFF3B30), Color(0xFFFF7A00)]
                  : const [Color(0xFFFF2D87), Color(0xFF7B2FF7)],
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 1),
          ),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.6,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        if (isHost && battle.isActive) ...[
          const SizedBox(width: 6),
          GestureDetector(
            onTap: widget.onEndEarly,
            child: _chip('End PK', Colors.black.withValues(alpha: 0.55)),
          ),
        ],
      ],
    );
  }

  Widget _resultPanel(PkBattle battle) {
    final closesAt = battle.resultEndsAt;
    final secondsLeft = closesAt == null ? 0 : closesAt.difference(DateTime.now()).inSeconds.clamp(0, 15);
    final winner = battle.winner;
    final String headline;
    if (battle.isDraw) {
      headline = "It's a draw!";
    } else if (winner != null) {
      headline = '${winner.displayName} wins!';
    } else {
      headline = 'Battle over';
    }
    final isHost = widget.onCloseResult != null;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: const Color(0xE61A1240),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFFD54F).withValues(alpha: 0.6)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            headline,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          Text(
            '${_left.score} : ${_right.score}${battle.endedEarly ? '  ·  ended early' : ''}',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(
            'Back to solo in ${secondsLeft}s',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 11),
          ),
          if (isHost) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: widget.onCloseResult,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.4)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: const Text('Back to solo', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
                if (widget.onRematch != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: widget.onRematch,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _pink,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: const Text('Rematch', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _VsBadge extends StatelessWidget {
  const _VsBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(colors: [Color(0xFFFF2D87), Color(0xFF2E9BFF)]),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 8)],
      ),
      child: const Text(
        'VS',
        style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic),
      ),
    );
  }
}

class _ResultBadge extends StatelessWidget {
  const _ResultBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = switch (label) {
      'WIN' => const [Color(0xFFFFD54F), Color(0xFFFF9F1A)],
      'LOSE' => const [Color(0xFF8E8E93), Color(0xFF48484A)],
      _ => const [Color(0xFF7B2FF7), Color(0xFF2E9BFF)],
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: colors),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Text(
        label,
        style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 2),
      ),
    );
  }
}
