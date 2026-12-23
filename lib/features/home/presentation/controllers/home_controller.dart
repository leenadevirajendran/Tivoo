import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../../core/services/tivoo_websocket_service.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';
import '../../data/mock_live_data.dart';
import '../../../broadcast/domain/models/live_filter.dart';
import '../../domain/models/live_stream_card_model.dart';
import '../../domain/models/streamer_story.dart';

class HomeState {
  final int selectedCategoryIndex;
  final List<String> categories;
  final List<StreamerStory> stories;
  final List<LiveStreamCardModel> allStreams;
  final bool isLoading;

  const HomeState({
    this.selectedCategoryIndex = 0,
    this.categories = MockLiveData.categories,
    this.stories = const [],
    this.allStreams = const [],
    this.isLoading = false,
  });

  List<LiveStreamCardModel> get filteredStreams {
    if (selectedCategoryIndex == 0) return allStreams;
    final categoryName = categories[selectedCategoryIndex];
    final filtered = allStreams.where((s) => s.category.toLowerCase() == categoryName.toLowerCase()).toList();
    return filtered.isNotEmpty ? filtered : allStreams;
  }

  HomeState copyWith({
    int? selectedCategoryIndex,
    List<String>? categories,
    List<StreamerStory>? stories,
    List<LiveStreamCardModel>? allStreams,
    bool? isLoading,
  }) {
    return HomeState(
      selectedCategoryIndex: selectedCategoryIndex ?? this.selectedCategoryIndex,
      categories: categories ?? this.categories,
      stories: stories ?? this.stories,
      allStreams: allStreams ?? this.allStreams,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

class HomeController extends StateNotifier<HomeState> with WidgetsBindingObserver {
  final Ref? _ref;

  /// The signed-in user's socket: the server says `live_rooms_changed` whenever someone
  /// goes live or ends, so the Live list updates on every phone without a pull.
  TivooWebSocketClient? _userSocket;
  String? _userSocketToken;

  HomeController([this._ref]) : super(const HomeState()) {
    if (_ref != null) WidgetsBinding.instance.addObserver(this);
    fetchLiveRooms();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the background: lives may have started or ended meanwhile.
    if (state == AppLifecycleState.resumed) fetchLiveRooms();
  }

  /// Opens (or reopens after a new sign-in) the socket that announces live list changes.
  void _ensureUserSocket(String? token) {
    if (_ref == null || token == null || token.isEmpty) return;
    if (_userSocket != null && _userSocketToken == token) return;
    _userSocket?.dispose();
    _userSocketToken = token;
    var connectedBefore = false;
    _userSocket = TivooWebSocketClient(
      path: '/ws/dm',
      token: token,
      onEvent: (event, _) {
        if (event == 'live_rooms_changed') fetchLiveRooms();
      },
      onConnectionChanged: (connected) {
        // After a dropped connection, catch up on anything missed while offline.
        if (connected && connectedBefore) fetchLiveRooms();
        if (connected) connectedBefore = true;
      },
    );
  }

  @override
  void dispose() {
    if (_ref != null) WidgetsBinding.instance.removeObserver(this);
    _userSocket?.dispose();
    super.dispose();
  }

  Future<void> fetchLiveRooms() async {
    if (!mounted) return;
    state = state.copyWith(isLoading: true);
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/live/rooms?status_filter=live');
      // Signed in, the server lists people you follow first and hides blocked people.
      final token = await SessionStorage.getAccessToken();
      _ensureUserSocket(token);
      final res = await TivooHttpClient.instance
          .get(url, headers: {
            if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          })
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && data['rooms'] is List) {
          final currentUser = _ref?.read(authControllerProvider).currentUser;
          final rooms = (data['rooms'] as List)
              .whereType<Map<String, dynamic>>()
              .map((r) {
            final hostId = r['hostId']?.toString() ?? '';
            final cover = ApiConfig.resolveMediaUrl(r['coverUrl']?.toString());
            final avatar = ApiConfig.resolveMediaUrl(r['hostAvatar']?.toString());
            final rawUsername = (r['hostUsername']?.toString() ?? '').trim();
            final rawName = (r['hostName']?.toString() ?? '').trim();

            String displayName;
            if (rawName.isNotEmpty &&
                rawName.toLowerCase() != 'creator' &&
                rawName.toLowerCase() != 'host') {
              displayName = rawName;
            } else if (rawUsername.isNotEmpty &&
                rawUsername.toLowerCase() != 'creator') {
              displayName = rawUsername;
            } else if (currentUser != null && hostId == currentUser.id) {
              final selfUsername = currentUser.username.trim();
              final selfName = currentUser.name.trim();
              displayName = selfUsername.isNotEmpty
                  ? selfUsername
                  : (selfName.isNotEmpty ? selfName : 'Tivoo user');
            } else {
              displayName = 'Tivoo user';
            }

            final title = (r['title']?.toString() ?? '').trim();
            final category = (r['category']?.toString() ?? '').trim();
            final viewerCount = (r['viewerCount'] as num?)?.toInt() ?? 0;
            final likesCount = (r['likesCount'] as num?)?.toInt() ?? 0;

            return LiveStreamCardModel(
              id: r['id']?.toString() ?? '',
              userId: hostId,
              streamerName: displayName,
              streamerBio: title,
              streamTitle: title,
              coverImageUrl: cover.isNotEmpty ? cover : null,
              streamerAvatarUrl: avatar.isNotEmpty ? avatar : null,
              viewersCount: '$viewerCount',
              diamondsCount: '${(r['totalGiftsDiamonds'] as num?)?.toInt() ?? 0}',
              likesCount: '$likesCount',
              heatScore: likesCount,
              isLive: r['status'] == 'live',
              activeFilter: LiveFilter.fromId(r['activeFilter']?.toString()),
              pkBattleId: (r['pkBattleId']?.toString() ?? '').isEmpty ? null : r['pkBattleId'].toString(),
              isPk: (r['pkBattleId']?.toString() ?? '').isNotEmpty,
              category: category.isNotEmpty ? category : 'Popular',
              tags: [
                if (category.isNotEmpty) category else 'Live',
                if (r['allowPk'] == true) 'PK Battle',
              ],
            );
          }).toList();
          if (mounted) state = state.copyWith(allStreams: rooms, isLoading: false);
          return;
        }
      }
    } catch (_) {}
    if (mounted) state = state.copyWith(isLoading: false);
  }

  void selectCategory(int index) {
    if (state.selectedCategoryIndex != index) {
      state = state.copyWith(selectedCategoryIndex: index);
    }
  }

  void addLiveStream(LiveStreamCardModel stream) {
    final updated = [stream, ...state.allStreams.where((s) => s.id != stream.id)];
    state = state.copyWith(allStreams: updated);
  }

  void removeLiveStream(String streamId) {
    state = state.copyWith(
      allStreams: state.allStreams.where((s) => s.id != streamId).toList(),
    );
  }

  void setStreams(List<LiveStreamCardModel> streams) {
    state = state.copyWith(allStreams: streams);
  }

  void clearStreams() {
    state = state.copyWith(allStreams: const []);
  }

  void toggleFollow(String streamId) {
    bool? nowFollowing;
    final updatedStreams = state.allStreams.map((stream) {
      if (stream.id == streamId) {
        nowFollowing = !stream.isFollowing;
        return stream.copyWith(isFollowing: nowFollowing);
      }
      return stream;
    }).toList();

    state = state.copyWith(allStreams: updatedStreams);
    if (nowFollowing != null && _ref != null) {
      _ref.read(profileControllerProvider.notifier).modifyFollowing(nowFollowing! ? 1 : -1);
      _ref.read(profileControllerProvider.notifier).modifyFollowers(nowFollowing! ? 1 : -1);
    }
  }
}

final homeControllerProvider = StateNotifierProvider<HomeController, HomeState>((ref) {
  return HomeController(ref);
});

// Selected navigation bar tab index provider
final bottomNavIndexProvider = StateProvider<int>((ref) => 0);
