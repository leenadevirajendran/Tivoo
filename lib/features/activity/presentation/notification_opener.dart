import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../chat_room/chat_room_party_screen.dart';
import '../../explore/presentation/screens/video_post_viewer_screen.dart';
import '../../home/domain/models/live_stream_card_model.dart';
import '../../live_stream/presentation/screens/live_stream_screen.dart';
import '../../profile/presentation/controllers/profile_controller.dart';
import '../../profile/presentation/screens/follow_requests_screen.dart';
import '../../profile/presentation/screens/profile_screen.dart';
import '../../wallet/presentation/screens/wallet_screen.dart';
import '../domain/models/activity_item_model.dart';
import 'controllers/activity_controller.dart';

LiveStreamCardModel _toLiveStreamCardModel(ActivityItemModel item) {
  return LiveStreamCardModel(
    id: (item.roomId != null && item.roomId!.isNotEmpty) ? item.roomId! : item.id,
    userId: item.actorId,
    streamerName: item.userName,
    streamerBio: item.subtitle ?? 'Live Room',
    streamerAvatarUrl: item.userAvatarUrl,
    streamerAssetPath: item.userAvatarAsset,
    coverImageUrl: item.previewImageUrl,
    coverAssetPath: item.previewAssetPath,
    viewersCount: item.viewersCount ?? '0',
    diamondsCount: '0',
    isLive: true,
  );
}

void _toast(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: const Color(0xFF192233),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
}

/// Opens what a notification is about (the reel, the profile, the live, the chat room…).
/// Used by the Notifications list and by tapped phone alerts, so both go to the same place.
Future<void> openNotification(
  BuildContext context,
  WidgetRef ref,
  ActivityItemModel item, {
  List<ActivityItemModel> allActivities = const [],
}) async {
  if (!item.isRead && item.id.isNotEmpty) {
    ref.read(activityControllerProvider.notifier).markAsRead(item.id);
  }

  switch (item.type) {
    case ActivityType.followRequest:
      if (!context.mounted) return;
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const FollowRequestsScreen()));
      return;

    case ActivityType.follow:
    case ActivityType.followAccepted:
      final actorId = item.actorId?.trim() ?? '';
      if (actorId.isEmpty) return;
      if (!context.mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ProfileScreen(
            streamer: LiveStreamCardModel(
              id: actorId,
              userId: actorId,
              streamerName: item.userName,
              streamerBio: item.actorUsername != null ? '@${item.actorUsername}' : '',
              streamerAvatarUrl: item.userAvatarUrl,
              viewersCount: '0',
              diamondsCount: '0',
            ),
          ),
        ),
      );
      return;

    case ActivityType.gift:
      if (!context.mounted) return;
      WalletScreen.push(context);
      return;

    case ActivityType.like:
    case ActivityType.comment:
    case ActivityType.mention:
      final videoId = item.videoId?.trim() ?? '';
      if (videoId.isNotEmpty) {
        final video = await ref.read(profileControllerProvider.notifier).fetchVideoById(videoId);
        if (!context.mounted) return;
        if (video != null) {
          await VideoPostViewerScreen.open(context, [video]);
          return;
        }
        _toast(context, 'This post is no longer available.');
      }
      final actorId = item.actorId?.trim() ?? '';
      if (actorId.isNotEmpty && context.mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ProfileScreen(
              streamer: LiveStreamCardModel(
                id: actorId,
                userId: actorId,
                streamerName: item.userName,
                streamerBio: '',
                streamerAvatarUrl: item.userAvatarUrl,
                viewersCount: '0',
                diamondsCount: '0',
              ),
            ),
          ),
        );
      }
      return;

    case ActivityType.roomInvite:
      final roomId = item.roomId?.trim() ?? '';
      if (roomId.isEmpty || !context.mounted) return;
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => ChatRoomPartyScreen(openRoomId: roomId)));
      return;

    case ActivityType.liveNow:
    case ActivityType.wentLive:
      // From a phone alert the list may not hold this live yet: open just this one.
      var liveItems = allActivities.where((i) => i.isLive).toList();
      if (!liveItems.contains(item)) liveItems = [item];
      final liveIndex = liveItems.indexOf(item).clamp(0, liveItems.length);
      final streams = liveItems.map(_toLiveStreamCardModel).toList();
      if (!context.mounted || streams.isEmpty) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => LiveStreamScreen(streams: streams, initialIndex: liveIndex),
        ),
      );
      return;

    default:
      final actorId = item.actorId?.trim() ?? '';
      if (actorId.isNotEmpty && context.mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ProfileScreen(
              streamer: LiveStreamCardModel(
                id: actorId,
                userId: actorId,
                streamerName: item.userName,
                streamerBio: '',
                streamerAvatarUrl: item.userAvatarUrl,
                viewersCount: '0',
                diamondsCount: '0',
              ),
            ),
          ),
        );
      }
  }
}
