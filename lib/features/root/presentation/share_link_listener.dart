import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/api_config.dart';
import '../../../core/network/tivoo_http_client.dart';
import '../../../core/services/session_storage.dart';
import '../../../core/services/share_links.dart';
import '../../../core/widgets/tivoo_toast.dart';
import '../../auth/presentation/controllers/auth_controller.dart';
import '../../chat_room/chat_room_party_screen.dart';
import '../../explore/presentation/controllers/posts_controller.dart';
import '../../explore/presentation/screens/video_post_viewer_screen.dart';
import '../../home/domain/models/live_stream_card_model.dart';
import '../../home/presentation/controllers/home_controller.dart';
import '../../live_stream/presentation/screens/live_stream_screen.dart';
import '../../profile/presentation/controllers/profile_controller.dart';
import '../../profile/presentation/screens/profile_screen.dart';

/// Opens tivoo.in links (live, chat room, reel, profile) once the main screen is up.
/// Sits invisibly inside the main navigation screen.
class ShareLinkListener extends ConsumerStatefulWidget {
  const ShareLinkListener({super.key});

  @override
  ConsumerState<ShareLinkListener> createState() => _ShareLinkListenerState();
}

class _ShareLinkListenerState extends ConsumerState<ShareLinkListener> {
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    DeepLinks.pending.addListener(_onLink);
    // A link that opened the app arrives before this screen exists.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onLink());
  }

  @override
  void dispose() {
    DeepLinks.pending.removeListener(_onLink);
    super.dispose();
  }

  Future<void> _onLink() async {
    if (!mounted || _opening) return;
    final target = DeepLinks.take();
    if (target == null) return;
    _opening = true;
    try {
      await _open(target);
    } finally {
      _opening = false;
    }
  }

  Future<void> _open(ShareLinkTarget target) async {
    final navigator = Navigator.of(context);
    switch (target.kind) {
      case ShareLinkKind.room:
        navigator.push(
          MaterialPageRoute(builder: (_) => ChatRoomPartyScreen(openRoomId: target.value)),
        );
        return;

      case ShareLinkKind.live:
        final room = await _fetchLiveRoom(target.value);
        if (!mounted) return;
        if (room == null) {
          _notAvailable('This live isn\'t available');
        } else if (room['status'] == 'ended') {
          _notAvailable('This live has ended');
        } else {
          final card = liveCardFromRoomJson(
            room,
            currentUser: ref.read(authControllerProvider).currentUser,
          );
          navigator.push(
            MaterialPageRoute(builder: (_) => LiveStreamScreen(streams: [card], initialIndex: 0)),
          );
        }
        return;

      case ShareLinkKind.reel:
        try {
          final token = await SessionStorage.getAccessToken();
          final post = await ref.read(postsRepositoryProvider).fetchVideo(target.value, token: token);
          if (!mounted) return;
          navigator.push(
            MaterialPageRoute(builder: (_) => VideoPostViewerScreen(posts: [post])),
          );
        } catch (_) {
          if (mounted) _notAvailable('This reel isn\'t available');
        }
        return;

      case ShareLinkKind.profile:
        final profile =
            await ref.read(profileControllerProvider.notifier).fetchPublicProfile(target.value);
        if (!mounted) return;
        if (profile == null) {
          _notAvailable('This account isn\'t available');
          return;
        }
        final me = ref.read(authControllerProvider).currentUser;
        navigator.push(
          MaterialPageRoute(
            builder: (_) => profile.id == me?.id
                ? const ProfileScreen()
                : ProfileScreen(
                    streamer: LiveStreamCardModel(
                      id: profile.id,
                      userId: profile.id,
                      streamerName: profile.name.isNotEmpty ? profile.name : profile.username,
                      streamerBio: profile.bio,
                      streamerAvatarUrl: profile.avatarUrl.isEmpty
                          ? null
                          : ApiConfig.resolveMediaUrl(profile.avatarUrl),
                      viewersCount: '0',
                      diamondsCount: '0',
                    ),
                  ),
          ),
        );
        return;
    }
  }

  Future<Map<String, dynamic>?> _fetchLiveRoom(String roomId) async {
    try {
      final token = await SessionStorage.getAccessToken();
      final res = await TivooHttpClient.instance
          .get(
            Uri.parse('${ApiConfig.baseUrl}/api/live/rooms/${Uri.encodeComponent(roomId)}'),
            headers: {if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body);
      return data is Map<String, dynamic> ? data : null;
    } catch (_) {
      return null;
    }
  }

  void _notAvailable(String title) {
    TivooToast.show(context, title: title, icon: Icons.link_off_rounded, isError: true);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
