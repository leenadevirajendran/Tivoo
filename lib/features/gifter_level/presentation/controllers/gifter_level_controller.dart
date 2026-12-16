import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../wallet/controllers/wallet_controller.dart';
import '../../data/mock_gifter_data.dart';
import '../../domain/models/gifter_level_model.dart';

enum MilestoneFilter {
  all,
  unlocked,
  locked,
}

class GifterLevelState {
  final GifterUserStatus userStatus;
  final List<GifterMilestone> milestones;
  final MilestoneFilter filter;
  final bool isGridView;
  final bool isLoading;
  final String? errorMessage;
  final GifterMilestone? selectedMilestone;

  const GifterLevelState({
    required this.userStatus,
    required this.milestones,
    this.filter = MilestoneFilter.all,
    this.isGridView = true,
    this.isLoading = false,
    this.errorMessage,
    this.selectedMilestone,
  });

  List<GifterMilestone> get filteredMilestones {
    switch (filter) {
      case MilestoneFilter.all:
        return milestones;
      case MilestoneFilter.unlocked:
        return milestones.where((m) => m.isUnlocked(userStatus.currentLevel)).toList();
      case MilestoneFilter.locked:
        return milestones.where((m) => !m.isUnlocked(userStatus.currentLevel)).toList();
    }
  }

  int get unlockedCount => milestones.where((m) => m.isUnlocked(userStatus.currentLevel)).length;
  int get lockedCount => milestones.where((m) => !m.isUnlocked(userStatus.currentLevel)).length;

  GifterLevelState copyWith({
    GifterUserStatus? userStatus,
    List<GifterMilestone>? milestones,
    MilestoneFilter? filter,
    bool? isGridView,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    GifterMilestone? selectedMilestone,
    bool clearSelectedMilestone = false,
  }) {
    return GifterLevelState(
      userStatus: userStatus ?? this.userStatus,
      milestones: milestones ?? this.milestones,
      filter: filter ?? this.filter,
      isGridView: isGridView ?? this.isGridView,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      selectedMilestone:
          clearSelectedMilestone ? null : (selectedMilestone ?? this.selectedMilestone),
    );
  }
}

class GifterLevelController extends StateNotifier<GifterLevelState> {
  final Ref? _ref;

  GifterLevelController([this._ref, bool autoLoad = true])
      : super(
          GifterLevelState(
            userStatus: _buildEmptyUserStatus(MockGifterData.milestones),
            milestones: MockGifterData.milestones,
            isLoading: autoLoad,
          ),
        ) {
    if (autoLoad) {
      loadGifterLevel();
    }
  }

  static GifterUserStatus _buildEmptyUserStatus(
    List<GifterMilestone> milestones, {
    int walletStars = 0,
  }) {
    final firstMilestone = milestones.isNotEmpty ? milestones.first : null;
    final needed = firstMilestone?.starsThresholdPlaceholder ?? 100;
    return GifterUserStatus(
      currentLevel: 0,
      tierName: 'Starter',
      starsSpentOnGifts: 0,
      purchasedStarsTotal: walletStars,
      currentMilestone: null,
      nextMilestone: firstMilestone,
      progressToNext: 0.0,
      starsNeededForNext: needed,
    );
  }

  Future<String?> _resolveToken() async {
    final token = _ref?.read(authControllerProvider).accessToken;
    if (token != null && token.isNotEmpty) return token;
    return SessionStorage.getAccessToken();
  }

  /// Loads live VIP tiers (`GET /api/vip/tiers`), authenticated gifter status (`GET /api/vip/me`),
  /// and current wallet balance (`walletProvider`).
  Future<void> loadGifterLevel() async {
    final ref = _ref;
    if (ref == null) return;
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final token = await _resolveToken();
      if (token != null && token.isNotEmpty) {
        // Ensure wallet balance reflects server coins.
        await ref.read(walletProvider.notifier).fetchWallet();
      }
      final walletBalance = ref.read(walletProvider).starBalance;

      final tiersFuture = TivooHttpClient.instance
          .get(Uri.parse('${ApiConfig.baseUrl}/api/vip/tiers'))
          .timeout(const Duration(seconds: 12));

      final meFuture = (token != null && token.isNotEmpty)
          ? TivooHttpClient.instance
              .get(
                Uri.parse('${ApiConfig.baseUrl}/api/vip/me'),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $token',
                },
              )
              .timeout(const Duration(seconds: 12))
          : Future.value(null);

      final tiersRes = await tiersFuture;
      final meRes = await meFuture;

      List<GifterMilestone> resolvedMilestones = state.milestones;
      if (tiersRes.statusCode == 200) {
        final tiersJson = jsonDecode(tiersRes.body);
        if (tiersJson is Map<String, dynamic> && tiersJson['tiers'] is List) {
          final parsed = (tiersJson['tiers'] as List)
              .whereType<Map<String, dynamic>>()
              .map(_milestoneFromBackend)
              .toList()
            ..sort((a, b) => a.level.compareTo(b.level));
          if (parsed.isNotEmpty) {
            resolvedMilestones = parsed;
          }
        }
      }

      if (meRes != null && meRes.statusCode == 200) {
        final meJson = jsonDecode(meRes.body);
        if (meJson is Map<String, dynamic>) {
          final status = _statusFromBackend(
            meJson,
            milestones: resolvedMilestones,
            walletStars: walletBalance,
          );
          state = state.copyWith(
            userStatus: status,
            milestones: resolvedMilestones,
            isLoading: false,
            clearError: true,
          );
          return;
        }
      }

      if (tiersRes.statusCode != 200 || (meRes != null && meRes.statusCode >= 400)) {
        final code = meRes?.statusCode ?? tiersRes.statusCode;
        state = state.copyWith(
          milestones: resolvedMilestones,
          userStatus: _buildEmptyUserStatus(resolvedMilestones, walletStars: walletBalance),
          isLoading: false,
          errorMessage: code == 401
              ? 'Please log in again to view your Gifter Level.'
              : 'Could not load your Gifter Level from the server.',
        );
        return;
      }

      state = state.copyWith(
        milestones: resolvedMilestones,
        userStatus: _buildEmptyUserStatus(resolvedMilestones, walletStars: walletBalance),
        isLoading: false,
        clearError: true,
      );
    } catch (_) {
      final walletBalance = ref.read(walletProvider).starBalance;
      state = state.copyWith(
        userStatus: GifterUserStatus(
          currentLevel: state.userStatus.currentLevel,
          tierName: state.userStatus.tierName,
          starsSpentOnGifts: state.userStatus.starsSpentOnGifts,
          purchasedStarsTotal: walletBalance,
          currentMilestone: state.userStatus.currentMilestone,
          nextMilestone: state.userStatus.nextMilestone,
          progressToNext: state.userStatus.progressToNext,
          starsNeededForNext: state.userStatus.starsNeededForNext,
        ),
        isLoading: false,
        errorMessage: 'Unable to reach server. Pull down or tap Retry.',
      );
    }
  }

  GifterMilestone _milestoneFromBackend(Map<String, dynamic> json) {
    final level = (json['level'] as num?)?.toInt() ?? 1;
    final template = MockGifterData.milestones.cast<GifterMilestone?>().firstWhere(
          (m) => m?.level == level,
          orElse: () => null,
        );

    final bracket = GifterTierBracketX.fromBackend(
      json['tierBracket']?.toString(),
      level: level,
    );
    final name = (json['name']?.toString().trim().isNotEmpty == true)
        ? json['name'].toString().trim()
        : (template?.tierName ?? 'Level $level Gifter');
    final minCoins = (json['minCoinsSpent'] as num?)?.toInt() ??
        (template?.starsThresholdPlaceholder ?? 0);

    final serverPerks = (json['perks'] as List<dynamic>?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const <String>[];

    List<GifterReward> rewards;
    if (template != null && serverPerks.isEmpty) {
      rewards = template.rewards;
    } else if (serverPerks.isNotEmpty) {
      rewards = serverPerks.map((perkName) {
        final matched = template?.rewards.cast<GifterReward?>().firstWhere(
              (r) => r?.name.toLowerCase() == perkName.toLowerCase(),
              orElse: () => null,
            );
        if (matched != null) return matched;
        return GifterReward(
          name: perkName,
          category: _inferRewardCategory(perkName),
          description: 'Unlocked when reaching $name (Level $level).',
        );
      }).toList();
    } else {
      rewards = [
        GifterReward(
          name: '$name Badge',
          category: GifterRewardCategory.levelBadge,
          description: 'Official prestige badge for reaching Level $level.',
        ),
      ];
    }

    return GifterMilestone(
      level: level,
      tierName: name,
      starsThresholdPlaceholder: minCoins,
      bracket: bracket,
      description: template?.description ??
          'Official $name prestige tier unlocked at $minCoins Stars spent.',
      rewards: rewards,
    );
  }

  GifterUserStatus _statusFromBackend(
    Map<String, dynamic> json, {
    required List<GifterMilestone> milestones,
    required int walletStars,
  }) {
    final currentLevel = (json['currentLevel'] as num?)?.toInt() ?? 0;
    final totalSpent = (json['totalCoinsSpent'] as num?)?.toInt() ?? 0;
    final tierName = (json['currentTierName']?.toString().trim().isNotEmpty == true)
        ? json['currentTierName'].toString().trim()
        : (currentLevel == 0 ? 'Starter' : 'Level $currentLevel');

    final unlocked = milestones.where((m) => m.level <= currentLevel).toList()
      ..sort((a, b) => a.level.compareTo(b.level));
    final currentMilestone = unlocked.isNotEmpty ? unlocked.last : null;

    final nextLevel = (json['nextLevel'] as num?)?.toInt();
    final nextMilestone = nextLevel != null
        ? milestones.cast<GifterMilestone?>().firstWhere(
              (m) => m?.level == nextLevel,
              orElse: () => milestones.cast<GifterMilestone?>().firstWhere(
                    (m) => m != null && m.level > currentLevel,
                    orElse: () => null,
                  ),
            )
        : milestones.cast<GifterMilestone?>().firstWhere(
              (m) => m != null && m.level > currentLevel,
              orElse: () => null,
            );

    final progressPct = (json['progressPercent'] as num?)?.toDouble() ?? 0.0;
    final progress = (progressPct / 100.0).clamp(0.0, 1.0);
    final coinsToNext = (json['coinsToNextLevel'] as num?)?.toInt() ??
        (nextMilestone != null
            ? (nextMilestone.starsThresholdPlaceholder - totalSpent)
                .clamp(0, nextMilestone.starsThresholdPlaceholder)
            : 0);

    return GifterUserStatus(
      currentLevel: currentLevel,
      tierName: tierName,
      starsSpentOnGifts: totalSpent,
      purchasedStarsTotal: walletStars,
      currentMilestone: currentMilestone,
      nextMilestone: nextMilestone,
      progressToNext: progress,
      starsNeededForNext: coinsToNext,
    );
  }

  static GifterRewardCategory _inferRewardCategory(String perkName) {
    final lower = perkName.toLowerCase();
    if (lower.contains('frame')) return GifterRewardCategory.profileFrame;
    if (lower.contains('badge')) return GifterRewardCategory.levelBadge;
    if (lower.contains('entrance')) return GifterRewardCategory.entranceEffect;
    if (lower.contains('chat')) return GifterRewardCategory.chatRecognition;
    if (lower.contains('title')) return GifterRewardCategory.specialTitle;
    if (lower.contains('recognition') || lower.contains('room')) {
      return GifterRewardCategory.liveRoomRecognition;
    }
    if (lower.contains('achievement') || lower.contains('trophy')) {
      return GifterRewardCategory.achievement;
    }
    if (lower.contains('effect') || lower.contains('animation') || lower.contains('decoration')) {
      return GifterRewardCategory.profileEffect;
    }
    return GifterRewardCategory.levelBadge;
  }

  void applyBackendData({
    required Map<String, dynamic> statusJson,
    List<Map<String, dynamic>>? tiersJson,
    int walletStars = 0,
  }) {
    final milestones = tiersJson != null && tiersJson.isNotEmpty
        ? (tiersJson.map(_milestoneFromBackend).toList()
          ..sort((a, b) => a.level.compareTo(b.level)))
        : state.milestones;
    state = state.copyWith(
      milestones: milestones,
      userStatus: _statusFromBackend(
        statusJson,
        milestones: milestones,
        walletStars: walletStars,
      ),
      isLoading: false,
      clearError: true,
    );
  }

  void setFilter(MilestoneFilter filter) {
    state = state.copyWith(filter: filter);
  }

  void toggleViewMode() {
    state = state.copyWith(isGridView: !state.isGridView);
  }

  void setGridView(bool isGrid) {
    state = state.copyWith(isGridView: isGrid);
  }

  void selectMilestone(GifterMilestone? milestone) {
    if (milestone == null) {
      state = state.copyWith(clearSelectedMilestone: true);
    } else {
      state = state.copyWith(selectedMilestone: milestone);
    }
  }
}

final gifterLevelControllerProvider =
    StateNotifierProvider<GifterLevelController, GifterLevelState>((ref) {
  return GifterLevelController(ref);
});
