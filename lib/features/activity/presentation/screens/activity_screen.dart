import 'package:tivoo/core/widgets/custom_avatar.dart';
import 'package:tivoo/features/profile/domain/models/follow_relationship.dart';
import 'package:tivoo/features/chat_room/chat_room_party_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/tivoo_toast.dart';
import '../../../messages/presentation/screens/direct_chat_screen.dart' show ChatOptionsSheet, ChatSheetOption;
import '../../../../core/widgets/luxury_atmosphere_background.dart';
import '../../../explore/presentation/screens/video_post_viewer_screen.dart';
import '../../../home/domain/models/live_stream_card_model.dart';
import '../../../home/presentation/controllers/home_controller.dart';
import '../../../live_stream/presentation/screens/live_stream_screen.dart';
import '../../../profile/presentation/controllers/follow_controller.dart';
import '../../../profile/presentation/controllers/follow_requests_controller.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';
import '../../../profile/presentation/screens/follow_requests_screen.dart';
import '../../../profile/presentation/screens/profile_screen.dart';
import '../../../wallet/presentation/screens/wallet_screen.dart';
import '../../domain/models/activity_item_model.dart';
import '../controllers/activity_controller.dart';
import '../widgets/activity_card.dart';
import '../widgets/activity_header.dart';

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

class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({super.key});

  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final isPushedRoute = Navigator.of(context).canPop();
      final isTabActive = ref.read(bottomNavIndexProvider) == 2;
      _refreshOnOpen(markRead: isPushedRoute || isTabActive);
    });
  }

  Future<void> _refreshOnOpen({required bool markRead}) async {
    final notifier = ref.read(activityControllerProvider.notifier);
    await notifier.fetchNotifications();
    if (!mounted) return;
    ref.read(followRequestsProvider.notifier).fetchRequests(silent: true);
    if (markRead && ref.read(activityControllerProvider).unreadCount > 0) {
      await notifier.markAllAsRead(preserveSessionHighlight: true);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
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

  Future<void> _onNotificationTap(
    ActivityItemModel item,
    List<ActivityItemModel> allActivities,
  ) async {
    if (!item.isRead) {
      ref.read(activityControllerProvider.notifier).markAsRead(item.id);
    }

    switch (item.type) {
      case ActivityType.followRequest:
        if (!mounted) return;
        await Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const FollowRequestsScreen()));
        return;

      case ActivityType.follow:
      case ActivityType.followAccepted:
        final actorId = item.actorId?.trim() ?? '';
        if (actorId.isEmpty) return;
        if (!mounted) return;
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
        if (!mounted) return;
        WalletScreen.push(context);
        return;

      case ActivityType.like:
      case ActivityType.comment:
      case ActivityType.mention:
        final videoId = item.videoId?.trim() ?? '';
        if (videoId.isNotEmpty) {
          final video = await ref.read(profileControllerProvider.notifier).fetchVideoById(videoId);
          if (!mounted) return;
          if (video != null) {
            await VideoPostViewerScreen.open(context, [video]);
            return;
          }
          _toast('This post is no longer available.');
        }
        final actorId = item.actorId?.trim() ?? '';
        if (actorId.isNotEmpty && mounted) {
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
        if (roomId.isEmpty || !mounted) return;
        await Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => ChatRoomPartyScreen(openRoomId: roomId)));
        return;

      case ActivityType.liveNow:
      case ActivityType.wentLive:
        final liveItems = allActivities.where((i) => i.isLive).toList();
        final liveIndex = liveItems.indexOf(item).clamp(0, liveItems.length);
        final streams = liveItems.map(_toLiveStreamCardModel).toList();
        if (!mounted || streams.isEmpty) return;
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => LiveStreamScreen(streams: streams, initialIndex: liveIndex),
          ),
        );
        return;

      default:
        final actorId = item.actorId?.trim() ?? '';
        if (actorId.isNotEmpty && mounted) {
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

  Widget _buildActivityRow(
    ActivityItemModel item,
    List<ActivityItemModel> allActivities,
    Map<String, FollowRelationship> followMap,
  ) {
    final actorId = item.actorId ?? '';
    final rel = actorId.isNotEmpty ? followMap[actorId] : null;
    final displayItem = item.copyWith(isFollowing: rel?.isFollowingOrMutual ?? item.isFollowing);

    final card = Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ActivityCard(
        activity: displayItem,
        onFollowBackTap: actorId.isEmpty
            ? null
            : () {
                final followCtrl = ref.read(followControllerProvider.notifier);
                if (displayItem.isFollowing) {
                  followCtrl.unfollow(actorId, onStatusNotify: _toast);
                } else {
                  followCtrl.sendFollowRequest(
                    actorId,
                    targetName: item.userName,
                    targetAvatar: item.userAvatarUrl ?? '',
                    onStatusNotify: _toast,
                  );
                }
              },
        onTap: () => _onNotificationTap(item, allActivities),
      ),
    );
    // Swipe left or long-press to hide, like Instagram.
    return Dismissible(
      key: ValueKey('notification_${item.id}'),
      direction: DismissDirection.endToStart,
      background: const _HideBackground(),
      onDismissed: (_) => _hide(item),
      child: GestureDetector(onLongPress: () => _showOptions(item), child: card),
    );
  }

  Future<void> _hide(ActivityItemModel item) async {
    final ok = await ref.read(activityControllerProvider.notifier).hideNotification(item.id);
    if (!ok && mounted) {
      TivooToast.show(context, title: 'Could not hide this notification. Try again.', isError: true);
    }
  }

  Future<void> _showOptions(ActivityItemModel item) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => const ChatOptionsSheet(
        options: [ChatSheetOption('hide', Icons.visibility_off_outlined, 'Hide notification')],
      ),
    );
    if (choice == 'hide' && mounted) await _hide(item);
  }

  Future<void> _confirmClearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16152B),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Clear all notifications?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'This removes every notification from this list. Follow requests and messages stay.',
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel', style: TextStyle(color: Colors.white70)),
          ),
          TextButton(
            key: const Key('confirm_clear_all'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Clear all',
              style: TextStyle(color: Color(0xFFFF4B6E), fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final cleared = await ref.read(activityControllerProvider.notifier).clearAll();
    if (!mounted) return;
    TivooToast.show(
      context,
      title: cleared ? 'Notifications cleared' : 'Could not clear notifications. Try again.',
      isError: !cleared,
    );
  }


  @override
  Widget build(BuildContext context) {
    ref.listen<int>(bottomNavIndexProvider, (prev, next) {
      if (next == 2 && prev != 2) {
        _refreshOnOpen(markRead: true);
      }
    });

    final state = ref.watch(activityControllerProvider);
    final followRequestsCount = ref.watch(pendingFollowRequestsCountProvider);
    final followMap = ref.watch(followControllerProvider);
    final allActivities = state.filteredActivities;
    // Headings (Today, Yesterday, ...) between the notifications, like Instagram.
    final now = DateTime.now();
    final rows = <Object>[];
    String? lastSection;
    for (final item in allActivities) {
      final section = activitySection(item.createdAt, now);
      if (section != lastSection) {
        rows.add(section);
        lastSection = section;
      }
      rows.add(item);
    }
    final requests = ref.watch(followRequestsProvider).requests;

    return Scaffold(
      backgroundColor: const Color(0xFF0C0B14),
      body: Stack(
        children: [
          const LuxuryAtmosphereBackground(),
          SafeArea(
            bottom: false,
            child: RefreshIndicator(
              color: const Color(0xFFFFD600),
              backgroundColor: const Color(0xFF16152B),
              onRefresh: () async {
                await ref.read(activityControllerProvider.notifier).fetchNotifications();
                await ref.read(followRequestsProvider.notifier).fetchRequests(silent: true);
              },
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                slivers: [
                  SliverToBoxAdapter(
                    child: ActivityHeader(
                      onClearAll: state.allActivities.isEmpty ? null : _confirmClearAll,
                    ),
                  ),

                  const SliverToBoxAdapter(child: SizedBox(height: 12)),

                  if (followRequestsCount > 0)
                    SliverToBoxAdapter(
                      child: _FollowRequestsRow(
                        requests: requests,
                        count: followRequestsCount,
                        onTap: () => Navigator.of(
                          context,
                        ).push(MaterialPageRoute(builder: (_) => const FollowRequestsScreen())),
                      ),
                    ),

                  if (state.isLoading && allActivities.isEmpty)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.only(top: 64),
                        child: Center(child: CircularProgressIndicator(color: Color(0xFFFFD600))),
                      ),
                    )
                  else if (state.errorMessage != null && allActivities.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 60, 24, 0),
                        child: Column(
                          children: [
                            const Icon(Icons.cloud_off_rounded, color: Color(0xFFFFD600), size: 42),
                            const SizedBox(height: 12),
                            Text(
                              state.errorMessage!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white70, fontSize: 14),
                            ),
                            const SizedBox(height: 14),
                            ElevatedButton(
                              onPressed: () => ref
                                  .read(activityControllerProvider.notifier)
                                  .fetchNotifications(),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFFFD600),
                                foregroundColor: Colors.black,
                              ),
                              child: const Text(
                                'Retry',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else if (allActivities.isEmpty && followRequestsCount == 0)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 60),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFF16152B),
                                  border: Border.all(color: Colors.white12),
                                ),
                                child: const Icon(
                                  Icons.notifications_none_rounded,
                                  size: 48,
                                  color: Color(0xFFFFD600),
                                ),
                              ),
                              const SizedBox(height: 18),
                              const Text(
                                'No Notifications Yet',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Follows, likes, comments, and gifts will appear here.',
                                style: TextStyle(color: Colors.white54, fontSize: 13),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.isTablet
                            ? ((context.screenWidth - 600) / 2).clamp(16.0, 200.0)
                            : 16.0,
                      ),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final row = rows[index];
                          if (row is String) return _SectionHeading(row);
                          return _buildActivityRow(
                            row as ActivityItemModel,
                            allActivities,
                            followMap,
                          );
                        }, childCount: rows.length),
                      ),
                    ),

                  SliverToBoxAdapter(
                    child: SizedBox(height: 100 + MediaQuery.paddingOf(context).bottom),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Red "Hide" strip behind a notification while it is swiped away.
class _HideBackground extends StatelessWidget {
  const _HideBackground();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.only(right: 24),
      alignment: Alignment.centerRight,
      decoration: BoxDecoration(
        color: const Color(0xFFFF4B6E).withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(18),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.visibility_off_outlined, color: Colors.white, size: 20),
          SizedBox(width: 6),
          Text(
            'Hide',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

/// "Today", "Yesterday", ... above a group of notifications.
class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

/// Instagram-style "Follow requests" row: the requesters' pictures and
/// "sapna_here + 2 others".
class _FollowRequestsRow extends StatelessWidget {
  const _FollowRequestsRow({required this.requests, required this.count, required this.onTap});

  final List<FollowRelationship> requests;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final first = requests.isNotEmpty ? requests.first : null;
    final firstName = first == null
        ? ''
        : (first.userName.isNotEmpty ? first.userName : first.userFullName);
    final others = count - 1;
    final subtitle = firstName.isEmpty
        ? '$count pending ${count == 1 ? 'request' : 'requests'}'
        : others > 0
        ? '$firstName + $others ${others == 1 ? 'other' : 'others'}'
        : firstName;
    final faces = requests.take(2).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Material(
        color: const Color(0xFF171333),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFFFD600).withValues(alpha: 0.45)),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 56,
                  height: 46,
                  child: faces.isEmpty
                      ? const Icon(
                          Icons.person_add_alt_1_rounded,
                          color: Color(0xFFFFD600),
                          size: 26,
                        )
                      : Stack(
                          children: [
                            for (var i = faces.length - 1; i >= 0; i--)
                              Positioned(
                                left: i * 14.0,
                                top: i * 8.0,
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF171333),
                                    shape: BoxShape.circle,
                                  ),
                                  child: CustomAvatar(
                                    radius: faces.length == 1 ? 21 : 17,
                                    imageUrl: faces[i].userAvatar,
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Follow requests',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 9,
                  height: 9,
                  decoration: const BoxDecoration(color: Color(0xFF2E9BFF), shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right_rounded, color: Colors.white70, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
