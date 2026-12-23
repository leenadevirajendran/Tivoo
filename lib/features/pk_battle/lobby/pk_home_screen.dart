// PK tab: the PK battles happening right now, from the server. Opened from Home's PK tab.

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/widgets/custom_avatar.dart';
import '../../broadcast/presentation/screens/go_live_broadcast_screen.dart';
import '../../home/domain/models/live_stream_card_model.dart';
import '../../live_stream/data/live_api.dart' show LiveApiException;
import '../../live_stream/presentation/screens/live_stream_screen.dart';
import '../data/pk_api.dart';
import '../domain/pk_battle_models.dart';

/// Lists live PK battles. Tapping one opens the first host's live, which shows the split screen.
class PkHomeScreen extends StatefulWidget {
  const PkHomeScreen({super.key});

  static Future<void> push(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PkHomeScreen()));
  }

  @override
  State<PkHomeScreen> createState() => _PkHomeScreenState();
}

class _PkHomeScreenState extends State<PkHomeScreen> {
  List<PkBattle> _battles = const [];
  bool _loading = true;
  String? _error;
  Timer? _refresh;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _load();
    // Scores change with every gift; a light refresh keeps the list honest.
    _refresh = Timer.periodic(const Duration(seconds: 15), (_) => _load());
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final battles = await PkApi.activeBattles();
      if (!mounted) return;
      setState(() {
        _battles = battles;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is LiveApiException ? e.message : 'Could not load PK battles.';
      });
    }
  }

  void _open(PkBattle battle) {
    final host = battle.hostA;
    final roomId = host.roomId;
    if (roomId == null) return;
    final card = LiveStreamCardModel(
      id: roomId,
      userId: host.id,
      streamerName: host.displayName,
      streamerBio: '${host.displayName} vs ${battle.hostB.displayName}',
      streamTitle: 'PK Battle',
      streamerAvatarUrl: host.avatarUrl.isNotEmpty ? host.avatarUrl : null,
      coverImageUrl: host.coverUrl.isNotEmpty ? host.coverUrl : null,
      isLive: true,
      isPk: true,
      pkBattleId: battle.id,
      viewersCount: '0',
      diamondsCount: '0',
    );
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => LiveStreamScreen(streams: [card], initialIndex: 0)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF07070D),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('PK Battles', style: TextStyle(fontWeight: FontWeight.w900)),
      ),
      body: RefreshIndicator(
        color: const Color(0xFFFF2D87),
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            _StartBanner(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const GoLiveBroadcastScreen()),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              _battles.isEmpty ? 'Live now' : 'Live now · ${_battles.length}',
              style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            if (_loading)
              const Padding(
                padding: EdgeInsets.only(top: 60),
                child: Center(child: CircularProgressIndicator(color: Color(0xFFFF2D87))),
              )
            else if (_error != null && _battles.isEmpty)
              _Empty(text: _error!)
            else if (_battles.isEmpty)
              const _Empty(text: 'No PK battles right now.\nGo live and start one!')
            else
              for (final battle in _battles)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _BattleCard(battle: battle, onTap: () => _open(battle)),
                ),
          ],
        ),
      ),
    );
  }
}

class _StartBanner extends StatelessWidget {
  const _StartBanner({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(colors: [Color(0xFFFF2D87), Color(0xFF7B2FF7), Color(0xFF2E9BFF)]),
        ),
        child: Row(
          children: [
            const Text('⚔️', style: TextStyle(fontSize: 34)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Start a PK battle',
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Go live, tap PK, and battle another host for gifts.',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white),
          ],
        ),
      ),
    );
  }
}

class _BattleCard extends StatelessWidget {
  const _BattleCard({required this.battle, required this.onTap});

  final PkBattle battle;
  final VoidCallback onTap;

  static String _clock(Duration d) =>
      '${d.inMinutes.toString().padLeft(2, '0')}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final a = battle.hostA;
    final b = battle.hostB;
    return Material(
      color: const Color(0xFF15102F),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: _host(a, const Color(0xFFFF2D87), alignEnd: false)),
                  Column(
                    children: [
                      const Text('VS',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic)),
                      const SizedBox(height: 2),
                      Text(
                        _clock(battle.remaining() + const Duration(milliseconds: 999)),
                        style: const TextStyle(
                          color: Color(0xFFFFD54F),
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  Expanded(child: _host(b, const Color(0xFF2E9BFF), alignEnd: true)),
                ],
              ),
              const SizedBox(height: 10),
              _ScoreLine(left: a.score, right: b.score),
            ],
          ),
        ),
      ),
    );
  }

  Widget _host(PkSide side, Color ring, {required bool alignEnd}) {
    final avatar = Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ring, width: 2)),
      child: CustomAvatar(
        radius: 20,
        imageUrl: side.avatarUrl.isNotEmpty ? side.avatarUrl : null,
        fallbackText: side.displayName,
      ),
    );
    final name = Flexible(
      child: Column(
        crossAxisAlignment: alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Text(side.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          Text('${side.score}', style: TextStyle(color: ring, fontWeight: FontWeight.w800, fontSize: 12)),
        ],
      ),
    );
    return Row(
      mainAxisAlignment: alignEnd ? MainAxisAlignment.end : MainAxisAlignment.start,
      children: alignEnd
          ? [name, const SizedBox(width: 8), avatar]
          : [avatar, const SizedBox(width: 8), name],
    );
  }
}

class _ScoreLine extends StatelessWidget {
  const _ScoreLine({required this.left, required this.right});

  final int left;
  final int right;

  @override
  Widget build(BuildContext context) {
    final total = left + right;
    final share = total == 0 ? 0.5 : (left / total).clamp(0.08, 0.92);
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 8,
        child: Row(
          children: [
            Expanded(flex: (share * 1000).round(), child: const ColoredBox(color: Color(0xFFFF2D87))),
            Expanded(flex: ((1 - share) * 1000).round(), child: const ColoredBox(color: Color(0xFF2E9BFF))),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 50),
      child: Column(
        children: [
          const Text('⚔️', style: TextStyle(fontSize: 42)),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 13),
          ),
        ],
      ),
    );
  }
}
