import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/luxe_theme.dart';
import '../../../pk_battle/lobby/pk_home_screen.dart';
import '../controllers/home_controller.dart';
import '../widgets/home_header.dart';
import '../widgets/home_hero_banner.dart';
import '../../domain/models/home_banner.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/services/session_storage.dart';
import '../../../../core/widgets/tivoo_toast.dart';
import '../../../explore/presentation/controllers/posts_controller.dart';
import '../../../explore/presentation/screens/video_post_viewer_screen.dart';
import '../../../live_stream/presentation/screens/live_stream_screen.dart';
import '../../../profile/presentation/open_user_profile.dart';
import '../widgets/popular_taalmil_view.dart';
import '../../../activity/presentation/controllers/activity_controller.dart';
import '../../../activity/presentation/screens/activity_screen.dart';
import '../../../broadcast/presentation/screens/go_live_broadcast_screen.dart';
import '../../../chat_room/chat_room_party_screen.dart';
import '../../../profile/presentation/controllers/follow_requests_controller.dart';
import '../../../profile/presentation/screens/find_people_screen.dart';
import '../../../wallet/presentation/screens/wallet_screen.dart';
import '../../../../core/theme/app_colors.dart';

/// Home: header, hero banner, category pills (Live / PK Battle / Chat Room / Popular)
/// and the 2-column grid of live cards. PK Battle and Chat Room open full screen.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  static const _live = 0, _pk = 1, _chat = 2, _popular = 3;
  int _tab = _live;

  void _onTab(int index) {
    if (index == _pk) {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (context) => const PkHomeScreen()));
      return;
    }
    if (index == _chat) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => ChatRoomPartyScreen(
            initialStage: 1,
            onBack: () => Navigator.of(context).pop(),
          ),
        ),
      );
      return;
    }
    setState(() => _tab = index);
  }

  /// A Home banner was tapped: open what it links to (see [BannerLink]).
  Future<void> _openBannerLink(String type, String value) async {
    switch (type) {
      case BannerLink.live:
        final streams = ref.read(homeControllerProvider).allStreams;
        if (streams.isEmpty) {
          _onTab(_live);
          return;
        }
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => LiveStreamScreen(streams: streams, initialIndex: 0)),
        );
      case BannerLink.goLive:
        _openGoLive();
      case BannerLink.pk:
        _onTab(_pk);
      case BannerLink.chatRoom:
        _onTab(_chat);
      case BannerLink.wallet:
        await WalletScreen.push(context);
      case BannerLink.profile:
        if (value.isNotEmpty) await openUserProfile(context, userId: value);
      case BannerLink.reel:
        if (value.isEmpty) return;
        try {
          final token = await SessionStorage.getAccessToken();
          final post = await ref.read(postsRepositoryProvider).fetchVideo(value, token: token);
          if (!mounted) return;
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => VideoPostViewerScreen(posts: [post])));
        } catch (_) {
          if (mounted) TivooToast.show(context, title: 'This reel isn\'t available', isError: true);
        }
      case BannerLink.url:
        final uri = Uri.tryParse(value);
        if (uri != null && uri.scheme == 'https') {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
    }
  }

  void _openGoLive() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const GoLiveBroadcastScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final streams = ref.watch(homeControllerProvider).allStreams;
    final shown = _tab == _popular
        ? ([...streams]
            ..sort((a, b) => (b.heatScore ?? 0).compareTo(a.heatScore ?? 0)))
        : streams;

    final notifCount = ref.watch(activityControllerProvider).unreadCount;

    return Scaffold(
      backgroundColor: kHomeNavy,
      body: Stack(
        children: [
          const Positioned.fill(child: LuxeBackdrop()),
          RefreshIndicator(
            color: AppColors.primaryPink,
            onRefresh: () {
              ref.invalidate(homeBannersProvider);
              return ref.read(homeControllerProvider.notifier).fetchLiveRooms();
            },
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              slivers: [
                SliverSafeArea(
                  bottom: false,
                  sliver: SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
                      child: HomeHeader(
                        notificationCount:
                            notifCount +
                            ref.watch(pendingFollowRequestsCountProvider),
                        onSearchTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const FindPeopleScreen(),
                            ),
                          );
                        },
                        onWalletTap: () => WalletScreen.push(context),
                        onNotificationsTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const ActivityScreen(),
                            ),
                          );
                        },
                        onGoLiveTap: _openGoLive,
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: HomeHeroBanner(
                      livesNow: streams.length,
                      onLink: _openBannerLink,
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: HomeCategoryTabs(
                      selectedIndex: _tab,
                      onSelected: _onTab,
                    ),
                  ),
                ),
                PopularTaalmilView(
                  streams: shown,
                  onFollowTap: (s) => ref
                      .read(homeControllerProvider.notifier)
                      .toggleFollow(s.id),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
