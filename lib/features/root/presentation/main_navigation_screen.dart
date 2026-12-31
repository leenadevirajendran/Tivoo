import 'package:tivoo/features/messages/presentation/controllers/messages_controller.dart';
import 'package:tivoo/features/messages/presentation/screens/direct_chat_screen.dart';
import 'package:tivoo/features/messages/presentation/screens/messages_inbox_screen.dart';
import 'package:tivoo/features/explore/presentation/widgets/background_upload_bar.dart';
import 'package:tivoo/features/root/presentation/push_notification_listener.dart';
import 'package:tivoo/features/root/presentation/share_link_listener.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/services/push_notifications.dart';
import '../../../../core/services/reel_video_manager.dart';
import '../../../../core/widgets/luxury_atmosphere_background.dart';
import '../../../../core/widgets/tivoo_toast.dart';
import '../../activity/domain/models/activity_item_model.dart';
import '../../activity/presentation/controllers/activity_controller.dart';
import '../../activity/presentation/screens/activity_screen.dart';
import '../../explore/presentation/screens/explore_screen.dart';
import '../../video_creator/presentation/screens/video_camera_screen.dart';
import '../../home/presentation/controllers/home_controller.dart';
import '../../home/presentation/screens/home_screen.dart';
import '../../home/presentation/widgets/floating_bottom_nav_bar.dart';
import '../../profile/presentation/controllers/follow_requests_controller.dart';
import '../../profile/presentation/screens/profile_screen.dart';

bool _appOnScreen() =>
    WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

/// The in-app banner's title. List titles like "liked your post" sit beside the name in
/// Notifications; alone in a banner they get the name in front, like the phone alert.
String bannerTitle(ActivityItemModel item) {
  final title = item.title.trim();
  if (title.isEmpty) return item.userName;
  final startsLower = title[0] != title[0].toUpperCase();
  return startsLower && item.userName.isNotEmpty ? '${item.userName} $title' : title;
}

class MainNavigationScreen extends ConsumerWidget {
  const MainNavigationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedIndex = ref.watch(bottomNavIndexProvider);

    // A notification arrived while the app is open: show a short banner, unless the
    // Activity tab is already on screen or it's a message (the inbox has its own badge).
    ref.listen<int>(activityControllerProvider.select((s) => s.liveId), (_, _) {
      final item = ref.read(activityControllerProvider).live;
      if (item == null || item.rawType == 'dm_received') return;
      if (ref.read(bottomNavIndexProvider) == 2) return;
      // Arrived while Tivoo was in the background: the phone alert already showed it.
      if (!_appOnScreen() || PushNotifications.wasOpened(item.id)) return;
      final title = bannerTitle(item);
      final body = item.subtitle?.trim() ?? '';
      TivooToast.show(
        context,
        title: title,
        message: body.isEmpty || body == title ? null : body,
        icon: _iconFor(item.type),
        duration: const Duration(milliseconds: 3200),
      );
    });
    // A message arrived: "anna sent you a message" / "3 new messages", never the text.
    // Tapping opens that chat (or the inbox when several people wrote).
    ref.listen<int>(messagesControllerProvider.select((s) => s.incomingId), (_, _) {
      final alert = ref.read(messagesControllerProvider).incoming;
      if (alert == null || !_appOnScreen()) return;
      TivooToast.show(
        context,
        title: alert.title,
        message: alert.message,
        icon: Icons.forum_rounded,
        duration: const Duration(seconds: 3),
        tag: 'incoming_message',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => alert.senders > 1
                ? const MessagesInboxScreen()
                : DirectChatScreen(
                    peerId: alert.peerId,
                    peerName: alert.name,
                    peerAvatar: alert.avatar,
                    peerUsername: alert.name,
                  ),
          ),
        ),
      );
    });
    final unreadNotifications =
        ref.watch(activityControllerProvider).unreadCount;
    final pendingFollowRequests = ref.watch(pendingFollowRequestsCountProvider);
    final totalBadgeCount = unreadNotifications + pendingFollowRequests;

    final pages = [
      const ExploreScreen(),
      const HomeScreen(),
      const ActivityScreen(),
      const ProfileScreen(),
    ];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // Opens tivoo.in links (live, room, reel, profile) tapped outside the app.
          const ShareLinkListener(),
          // Registers this phone for alerts and opens tapped ones.
          const PushNotificationListener(),
          // Global Luxury Atmosphere Background (keep video off so hardware decoders stay free for Reels/Live).
          // Reels covers it completely, so its animations stop there instead of costing every frame.
          Positioned.fill(
            child: TickerMode(
              enabled: selectedIndex != 0,
              child: const RepaintBoundary(
                child: LuxuryAtmosphereBackground(showBackgroundVideo: false),
              ),
            ),
          ),

          // Current Page. Hidden tabs keep their state but stop their animations.
          IndexedStack(
            index: selectedIndex,
            children: [
              for (var i = 0; i < pages.length; i++)
                TickerMode(
                  enabled: i == selectedIndex,
                  child: RepaintBoundary(child: pages[i]),
                ),
            ],
          ),

          // A post uploading in the background: "Posting… 45%", then "Posted".
          const Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: SafeArea(bottom: false, child: BackgroundUploadBar()),
          ),

          // Floating Curved Bottom Navigation Bar
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: FloatingBottomNavBar(
              currentIndex: selectedIndex,
              activityBadgeCount: totalBadgeCount,
              onTap: (index) {
                if (index != 0) {
                  ReelVideoManager.instance.pauseAll();
                }
                if (index == 2) {
                  ref.read(activityControllerProvider.notifier).fetchNotifications();
                }
                ref.read(bottomNavIndexProvider.notifier).state = index;
              },
              onGoLiveTap: () => _showCreationChoiceSheet(context),
            ),
          ),
        ],
      ),
    );
  }

  void _showCreationChoiceSheet(BuildContext context) {
    ReelVideoManager.instance.pauseAll();
    final mq = MediaQuery.of(context);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: const Color(0xFF131522),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border.all(color: const Color(0x3300E5FF), width: 1.2),
          boxShadow: const [
            BoxShadow(
              color: Colors.black87,
              blurRadius: 32,
              offset: Offset(0, -6),
            ),
          ],
        ),
        padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + mq.padding.bottom),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Create & Upload',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Record, edit, apply filters & publish reels to Explore',
                style: TextStyle(color: Colors.white54, fontSize: 12),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              // Upload New Video
              _ChoiceTile(
                icon: Icons.video_library_rounded,
                gradient: const [Color(0xFF00E5FF), Color(0xFF7000FF)],
                glowColor: const Color(0x5500E5FF),
                title: 'Upload New Video',
                subtitle: 'Record, edit, apply filters & publish reels to Explore',
                badge: 'CREATOR',
                onTap: () {
                  Navigator.of(ctx).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const VideoCameraScreen()),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  final IconData icon;
  final List<Color> gradient;
  final Color glowColor;
  final String title;
  final String subtitle;
  final String badge;
  final VoidCallback onTap;

  const _ChoiceTile({
    required this.icon,
    required this.gradient,
    required this.glowColor,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF1B1E30),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white12, width: 1.0),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: gradient),
                boxShadow: [
                  BoxShadow(color: glowColor, blurRadius: 14, offset: const Offset(0, 3)),
                ],
              ),
              child: Icon(icon, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: gradient),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          badge,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(color: Colors.white60, fontSize: 11),
                  ),
                ],
              ),
            ),
            const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white38, size: 14),
          ],
        ),
      ),
    );
  }
}

IconData _iconFor(ActivityType type) => switch (type) {
      ActivityType.like => Icons.favorite_rounded,
      ActivityType.comment || ActivityType.mention => Icons.mode_comment_rounded,
      ActivityType.follow || ActivityType.followAccepted => Icons.person_add_alt_1_rounded,
      ActivityType.followRequest => Icons.how_to_reg_rounded,
      ActivityType.gift || ActivityType.topGifter => Icons.card_giftcard_rounded,
      ActivityType.liveNow || ActivityType.wentLive => Icons.sensors_rounded,
      _ => Icons.notifications_active_rounded,
    };
