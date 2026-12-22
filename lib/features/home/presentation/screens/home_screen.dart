import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/luxe_theme.dart';
import '../../../pk_battle/lobby/pk_home_screen.dart';
import '../controllers/home_controller.dart';
import '../widgets/home_header.dart';
import '../widgets/home_hero_banner.dart';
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
            onRefresh: () =>
                ref.read(homeControllerProvider.notifier).fetchLiveRooms(),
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
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14),
                    child: HomeHeroBanner(),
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
