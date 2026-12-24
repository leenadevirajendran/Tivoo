import 'dart:async';

import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import '../../../core/widgets/custom_avatar.dart';
import '../../live_stream/data/live_api.dart' show LiveApiException;
import '../../live_stream/data/live_media_session.dart';
import '../data/pk_api.dart';
import '../domain/pk_battle_models.dart';

/// The other host's video during a PK battle (right half of the split screen).
///
/// Connects with a watch-only pass from `GET /api/pk/battles/{id}/media`, so it never counts
/// as a viewer of that live. The sound plays too, so both hosts can talk to each other.
/// Shows the host's photo while connecting or if their video is unavailable.
class PkOpponentVideo extends StatefulWidget {
  const PkOpponentVideo({
    super.key,
    required this.battleId,
    required this.myRoomId,
    required this.opponent,
  });

  final String battleId;

  /// The live this phone is in (the host's own live, or the live a viewer is watching).
  final String myRoomId;
  final PkSide opponent;

  @override
  State<PkOpponentVideo> createState() => _PkOpponentVideoState();
}

class _PkOpponentVideoState extends State<PkOpponentVideo> {
  LiveViewerMedia? _media;
  bool _failed = false;

  /// The other host's account is private and you don't follow them.
  bool _private = false;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    try {
      final pass = await PkApi.media(widget.battleId, roomId: widget.myRoomId);
      if (!mounted || !pass.canConnect) {
        if (mounted) setState(() => _failed = true);
        return;
      }
      final media = LiveViewerMedia(hostIdentity: pass.hostId);
      _media = media;
      setState(() {});
      await media.connect(url: pass.serverUrl, token: pass.token);
    } on LiveApiException catch (e) {
      if (mounted) {
        setState(() {
          _failed = true;
          _private = e.statusCode == 403;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    final media = _media;
    _media = null;
    if (media != null) unawaited(media.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = _media;
    if (media == null || _failed) return _placeholder(connecting: !_failed);
    return ValueListenableBuilder<lk.VideoTrack?>(
      valueListenable: media.hostVideo,
      builder: (context, track, _) {
        if (track == null) return _placeholder(connecting: true);
        return lk.VideoTrackRenderer(track, fit: lk.VideoViewFit.cover);
      },
    );
  }

  Widget _placeholder({required bool connecting}) {
    final opponent = widget.opponent;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1B2450), Color(0xFF0B0F24)],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CustomAvatar(
              radius: 30,
              imageUrl: opponent.avatarUrl.isNotEmpty ? opponent.avatarUrl : null,
              fallbackText: opponent.displayName,
            ),
            const SizedBox(height: 10),
            Text(
              connecting ? 'Connecting…' : (_private ? 'Private account' : 'Video unavailable'),
              style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}
