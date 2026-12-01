import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/custom_avatar.dart';
import '../controllers/leaderboard_controller.dart';

/// Interactive modal sheet displaying real-time Top Gifters, Top Streamers, and VIP Status.
class LeaderboardSheet extends ConsumerStatefulWidget {
  const LeaderboardSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const LeaderboardSheet(),
    );
  }

  @override
  ConsumerState<LeaderboardSheet> createState() => _LeaderboardSheetState();
}

class _LeaderboardSheetState extends ConsumerState<LeaderboardSheet> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  int _selectedPeriodIndex = 0; // 0: Daily, 1: Weekly, 2: Monthly
  final List<String> _periods = ['daily', 'weekly', 'monthly'];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(leaderboardControllerProvider);
    final notifier = ref.read(leaderboardControllerProvider.notifier);

    return Container(
      height: MediaQuery.of(context).size.height * 0.82,
      decoration: const BoxDecoration(
        color: Color(0xFF13111E),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          // Drag handle
          Container(
            margin: const EdgeInsets.only(top: 12, bottom: 8),
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.emoji_events_rounded, color: AppColors.primaryYellow, size: 24),
                    const SizedBox(width: 8),
                    const Text(
                      'Rankings & VIP',
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
                if (state.myVipStatus != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.primaryYellow.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.primaryYellow.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      'VIP Level ${state.myVipStatus!.currentVipLevel} • ${state.myVipStatus!.currentVipName}',
                      style: const TextStyle(color: AppColors.primaryYellow, fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
          ),

          // Period Chips: Daily, Weekly, Monthly
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: Row(
              children: List.generate(_periods.length, (idx) {
                final isSelected = _selectedPeriodIndex == idx;
                final labels = ['Daily', 'Weekly', 'Monthly'];
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(labels[idx]),
                    selected: isSelected,
                    onSelected: (val) {
                      if (val) {
                        setState(() => _selectedPeriodIndex = idx);
                        notifier.fetchLeaderboard(period: _periods[idx]);
                      }
                    },
                    selectedColor: AppColors.primaryYellow,
                    backgroundColor: const Color(0xFF1E1C2D),
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.black : Colors.white70,
                      fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                );
              }),
            ),
          ),

          // Tabs: Top Gifters vs Top Streamers
          TabBar(
            controller: _tabController,
            indicatorColor: AppColors.primaryYellow,
            labelColor: AppColors.primaryYellow,
            unselectedLabelColor: Colors.white60,
            tabs: const [
              Tab(text: 'Top Gifters ⭐'),
              Tab(text: 'Top Streamers 💎'),
            ],
          ),

          // Tab views
          Expanded(
            child: state.isLoading
                ? const Center(child: CircularProgressIndicator(color: AppColors.primaryYellow))
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildRankList(state.topGifters, isGifter: true),
                      _buildRankList(state.topStreamers, isGifter: false),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildRankList(List<dynamic> items, {required bool isGifter}) {
    if (items.isEmpty) {
      return Center(
        child: Text(
          'No rankings recorded for this period yet.',
          style: TextStyle(color: Colors.white.withValues(alpha: 0.5), fontSize: 13),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      itemCount: items.length,
      separatorBuilder: (_, _) => const Divider(color: Colors.white10, height: 1),
      itemBuilder: (ctx, i) {
        final item = items[i];
        final rank = item.rank;
        Color badgeColor = Colors.white54;
        if (rank == 1) badgeColor = const Color(0xFFFFD700);
        if (rank == 2) badgeColor = const Color(0xFFC0C0C0);
        if (rank == 3) badgeColor = const Color(0xFFCD7F32);

        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: SizedBox(
            width: 32,
            child: Center(
              child: Text(
                '$rank',
                style: TextStyle(
                  color: badgeColor,
                  fontWeight: FontWeight.w900,
                  fontSize: rank <= 3 ? 18 : 14,
                ),
              ),
            ),
          ),
          title: Row(
            children: [
              CustomAvatar(
                imageUrl: item.avatarUrl,
                radius: 19,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name.isNotEmpty ? item.name : item.username,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    if (item.vipLevelName.isNotEmpty)
                      Text(
                        'VIP ${item.vipLevel} • ${item.vipLevelName}',
                        style: const TextStyle(color: AppColors.primaryYellow, fontSize: 11),
                      ),
                  ],
                ),
              ),
            ],
          ),
          trailing: Text(
            '${item.score} ${isGifter ? '⭐' : '💎'}',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14),
          ),
        );
      },
    );
  }
}
