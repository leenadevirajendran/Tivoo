import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../../../../core/config/api_config.dart';
import '../../../../core/services/session_storage.dart';
import '../../domain/models/activity_item_model.dart';

class ActivityState {
  final int selectedCategoryIndex;
  final List<String> categories;
  final List<ActivityItemModel> allActivities;
  final bool isLoading;

  const ActivityState({
    this.selectedCategoryIndex = 0,
    this.categories = const ['All', 'Live', 'Following', 'Likes', 'Mentions'],
    this.allActivities = const [],
    this.isLoading = false,
  });

  List<ActivityItemModel> get filteredActivities {
    if (selectedCategoryIndex == 0) return allActivities;
    final category = categories[selectedCategoryIndex].toLowerCase();
    final results = allActivities.where((a) {
      return a.category.toLowerCase() == category;
    }).toList();
    return results.isNotEmpty ? results : allActivities;
  }

  ActivityState copyWith({
    int? selectedCategoryIndex,
    List<String>? categories,
    List<ActivityItemModel>? allActivities,
    bool? isLoading,
  }) {
    return ActivityState(
      selectedCategoryIndex:
          selectedCategoryIndex ?? this.selectedCategoryIndex,
      categories: categories ?? this.categories,
      allActivities: allActivities ?? this.allActivities,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

class ActivityController extends StateNotifier<ActivityState> {
  ActivityController() : super(const ActivityState()) {
    fetchNotifications();
  }

  Future<void> fetchNotifications({String? token}) async {
    state = state.copyWith(isLoading: true);
    try {
      token ??= await SessionStorage.getAccessToken();
      final url = Uri.parse('${ApiConfig.baseUrl}/api/notifications');
      final headers = <String, String>{
        'Content-Type': 'application/json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      };
      final res = await http.get(url, headers: headers).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && data['notifications'] is List) {
          final list = (data['notifications'] as List).map((n) {
            final typeStr = n['notificationType']?.toString().toLowerCase() ?? '';
            final type = _mapType(typeStr);
            final actorName = n['data']?['actorName']?.toString() ?? 'Tivoo User';
            final avatar = n['data']?['actorAvatar']?.toString();

            return ActivityItemModel(
              id: n['id']?.toString() ?? '',
              type: type,
              userName: actorName,
              userAvatarUrl: (avatar != null && avatar.isNotEmpty) ? avatar : null,
              title: n['title']?.toString() ?? '',
              subtitle: n['body']?.toString(),
              timeAgo: _formatTimeAgo(n['createdAt']?.toString()),
              category: 'All',
            );
          }).toList();
          state = state.copyWith(allActivities: list, isLoading: false);
          return;
        }
      }
    } catch (_) {}
    state = state.copyWith(isLoading: false);
  }

  Future<void> markAllAsRead() async {
    try {
      final token = await SessionStorage.getAccessToken();
      final url = Uri.parse('${ApiConfig.baseUrl}/api/notifications/read-all');
      await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 10));
      fetchNotifications();
    } catch (_) {}
  }

  Future<void> registerDeviceToken(String fcmToken, {String platform = 'android'}) async {
    try {
      final token = await SessionStorage.getAccessToken();
      final url = Uri.parse('${ApiConfig.baseUrl}/api/notifications/devices');
      await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'fcmToken': fcmToken,
          'platform': platform,
        }),
      ).timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  ActivityType _mapType(String type) {
    if (type.contains('live')) return ActivityType.liveNow;
    if (type.contains('like')) return ActivityType.like;
    if (type.contains('follow')) return ActivityType.follow;
    if (type.contains('gift')) return ActivityType.gift;
    if (type.contains('family')) return ActivityType.familyJoinRequest;
    return ActivityType.milestone;
  }

  String _formatTimeAgo(String? iso) {
    if (iso == null || iso.isEmpty) return 'Just now';
    final dt = DateTime.tryParse(iso);
    if (dt == null) return 'Just now';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  void selectCategory(int index) {
    if (state.selectedCategoryIndex != index) {
      state = state.copyWith(selectedCategoryIndex: index);
    }
  }

  void toggleFollow(String id) {
    final updated = state.allActivities.map((act) {
      if (act.id == id) {
        return act.copyWith(isFollowing: !act.isFollowing);
      }
      return act;
    }).toList();

    state = state.copyWith(allActivities: updated);
  }
}

final activityControllerProvider =
    StateNotifierProvider<ActivityController, ActivityState>((ref) {
  return ActivityController();
});
