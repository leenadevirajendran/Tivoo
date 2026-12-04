import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/luxury_atmosphere_background.dart';
import '../../../family/presentation/controllers/family_controller.dart';
import '../../../home/domain/models/live_stream_card_model.dart';
import '../../../live_stream/presentation/screens/live_stream_screen.dart';
import '../../../profile/presentation/controllers/follow_requests_controller.dart';
import '../../../profile/presentation/screens/follow_requests_screen.dart';
import '../../domain/models/activity_item_model.dart';
import '../controllers/activity_controller.dart';
import '../widgets/activity_card.dart';
import '../widgets/activity_header.dart';

LiveStreamCardModel _toLiveStreamCardModel(ActivityItemModel item) {
  return LiveStreamCardModel(
    id: item.id,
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

String _formatTimeAgo(DateTime dt) {
  final diff = DateTime.now().difference(dt);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}

class ActivityScreen extends ConsumerWidget {
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(activityControllerProvider);
    final controller = ref.read(activityControllerProvider.notifier);
    final familyState = ref.watch(familyControllerProvider);
    final family = familyState.currentFamily;
    final pendingRequests = family.pendingRequests;
    final followRequestsCount = ref.watch(pendingFollowRequestsCountProvider);

    // Convert live family join requests into high-priority notifications
    final familyJoinItems = pendingRequests.map((req) {
      return ActivityItemModel(
        id: 'act_family_${req.id}',
        type: ActivityType.familyJoinRequest,
        userName: req.userName,
        userAvatarAsset: req.userAvatar,
        title: 'requested to join Family',
        subtitle: '${req.userTikiId} • Needs Leader Approval',
        subSubtitle: 'Team: ${family.name}',
        timeAgo: _formatTimeAgo(req.requestedAt),
        category: 'All',
        requestId: req.id,
        applicantId: req.userTikiId,
        familyName: family.name,
      );
    }).toList();

    // Filter other activities, removing any old static family requests
    final otherActivities = state.allActivities
        .where((i) => i.type != ActivityType.topGifter && i.type != ActivityType.familyJoinRequest)
        .toList();

    final allActivities = [...familyJoinItems, ...otherActivities];

    return Scaffold(
      backgroundColor: const Color(0xFF0C0B14),
      body: Stack(
        children: [
          const LuxuryAtmosphereBackground(),
          SafeArea(
            bottom: false,
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                // 1. Top Header: Title, Subtitle, Back button (when pushed)
                SliverToBoxAdapter(
                  child: ActivityHeader(
                    onNotificationTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Notifications are all caught up!'),
                          duration: Duration(seconds: 1),
                        ),
                      );
                    },
                  ),
                ),

                const SliverToBoxAdapter(child: SizedBox(height: 12)),

                if (followRequestsCount > 0)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: InkWell(
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const FollowRequestsScreen(),
                            ),
                          );
                        },
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF171333),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFFFFD600).withValues(
                                alpha: 0.45,
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.person_add_alt_1_rounded,
                                color: Color(0xFFFFD600),
                                size: 22,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Follow requests',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      '$followRequestsCount pending ${followRequestsCount == 1 ? 'request' : 'requests'}',
                                      style: const TextStyle(
                                        color: Colors.white60,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFD600),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '$followRequestsCount',
                                  style: const TextStyle(
                                    color: Colors.black,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: Colors.white70,
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                // 2. Activity / Notification Items List
                if (allActivities.isEmpty && followRequestsCount == 0)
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
                              'No Activities Yet',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Follow creators and watch streams to receive updates.',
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
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final item = allActivities[index];

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: ActivityCard(
                            activity: item,
                            onFollowBackTap: () {
                              controller.toggleFollow(item.id);
                            },
                            onTap: () {
                              if (item.isLive) {
                                final liveItems = allActivities
                                    .where((i) => i.isLive)
                                    .toList();
                                final liveIndex = liveItems.indexOf(item);
                                final streams = liveItems
                                    .map(_toLiveStreamCardModel)
                                    .toList();

                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (context) => LiveStreamScreen(
                                      streams: streams,
                                      initialIndex: liveIndex,
                                    ),
                                  ),
                                );
                              }
                            },
                          ),
                        );
                      },
                      childCount: allActivities.length,
                    ),
                  ),
                ),

                // Bottom space for floating bottom nav bar or safe area
                SliverToBoxAdapter(
                  child: SizedBox(height: 100 + MediaQuery.paddingOf(context).bottom),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
