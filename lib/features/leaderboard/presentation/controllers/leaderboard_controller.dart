import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/models/leaderboard_models.dart';

class LeaderboardState {
  final List<LeaderboardItem> topGifters;
  final List<LeaderboardItem> topStreamers;
  final UserVipStatus? myVipStatus;
  final List<VipTier> vipTiers;
  final String activePeriod; // 'daily' | 'weekly' | 'monthly'
  final bool isLoading;

  const LeaderboardState({
    this.topGifters = const [],
    this.topStreamers = const [],
    this.myVipStatus,
    this.vipTiers = const [],
    this.activePeriod = 'daily',
    this.isLoading = false,
  });

  LeaderboardState copyWith({
    List<LeaderboardItem>? topGifters,
    List<LeaderboardItem>? topStreamers,
    UserVipStatus? myVipStatus,
    List<VipTier>? vipTiers,
    String? activePeriod,
    bool? isLoading,
  }) {
    return LeaderboardState(
      topGifters: topGifters ?? this.topGifters,
      topStreamers: topStreamers ?? this.topStreamers,
      myVipStatus: myVipStatus ?? this.myVipStatus,
      vipTiers: vipTiers ?? this.vipTiers,
      activePeriod: activePeriod ?? this.activePeriod,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

class LeaderboardController extends StateNotifier<LeaderboardState> {
  final Ref? _ref;

  LeaderboardController([this._ref]) : super(const LeaderboardState()) {
    fetchLeaderboard(period: 'daily');
    fetchVipInfo();
  }

  Future<String?> _getToken() async {
    String? token = _ref?.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) {
      token = await SessionStorage.getAccessToken();
    }
    return token;
  }

  Future<void> fetchLeaderboard({String period = 'daily'}) async {
    state = state.copyWith(activePeriod: period, isLoading: true);

    try {
      // 1. Fetch Top Gifters
      final giftersUrl = Uri.parse('${ApiConfig.baseUrl}/api/leaderboards/gifters?period=$period&limit=50');
      final giftersRes = await TivooHttpClient.instance.get(giftersUrl).timeout(const Duration(seconds: 15));

      List<LeaderboardItem> gifters = [];
      if (giftersRes.statusCode == 200) {
        final data = jsonDecode(giftersRes.body);
        if (data is Map<String, dynamic> && data['items'] is List) {
          gifters = (data['items'] as List)
              .map((i) => LeaderboardItem.fromJson(i as Map<String, dynamic>, baseUrl: ApiConfig.baseUrl))
              .toList();
        }
      }

      // 2. Fetch Top Streamers
      final streamersUrl = Uri.parse('${ApiConfig.baseUrl}/api/leaderboards/streamers?period=$period&limit=50');
      final streamersRes = await TivooHttpClient.instance.get(streamersUrl).timeout(const Duration(seconds: 15));

      List<LeaderboardItem> streamers = [];
      if (streamersRes.statusCode == 200) {
        final data = jsonDecode(streamersRes.body);
        if (data is Map<String, dynamic> && data['items'] is List) {
          streamers = (data['items'] as List)
              .map((i) => LeaderboardItem.fromJson(i as Map<String, dynamic>, baseUrl: ApiConfig.baseUrl))
              .toList();
        }
      }

      state = state.copyWith(
        topGifters: gifters,
        topStreamers: streamers,
        isLoading: false,
      );
    } catch (_) {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> fetchVipInfo() async {
    try {
      final token = await _getToken();

      // 1. Fetch VIP Tiers
      final tiersUrl = Uri.parse('${ApiConfig.baseUrl}/api/vip/tiers');
      final tiersRes = await TivooHttpClient.instance.get(tiersUrl).timeout(const Duration(seconds: 10));
      List<VipTier> tiers = [];
      if (tiersRes.statusCode == 200) {
        final data = jsonDecode(tiersRes.body);
        if (data is Map<String, dynamic> && data['tiers'] is List) {
          tiers = (data['tiers'] as List).map((t) => VipTier.fromJson(t as Map<String, dynamic>)).toList();
        }
      }

      // 2. Fetch My VIP Status
      UserVipStatus? myVip;
      if (token != null && token.isNotEmpty) {
        final myVipUrl = Uri.parse('${ApiConfig.baseUrl}/api/vip/me');
        final myVipRes = await TivooHttpClient.instance.get(
          myVipUrl,
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 10));

        if (myVipRes.statusCode == 200) {
          myVip = UserVipStatus.fromJson(jsonDecode(myVipRes.body) as Map<String, dynamic>);
        }
      }

      state = state.copyWith(
        vipTiers: tiers,
        myVipStatus: myVip,
      );
    } catch (_) {}
  }
}

final leaderboardControllerProvider =
    StateNotifierProvider<LeaderboardController, LeaderboardState>((ref) {
  return LeaderboardController(ref);
});
