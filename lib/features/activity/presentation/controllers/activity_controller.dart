import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/models/activity_item_model.dart';
import '../../../../core/utils/server_time.dart';

class ActivityState {
  final int selectedCategoryIndex;
  final List<String> categories;
  final List<ActivityItemModel> allActivities;
  final int unreadCount;
  final bool isLoading;
  final String? errorMessage;

  const ActivityState({
    this.selectedCategoryIndex = 0,
    this.categories = const ['All', 'Live', 'Following', 'Likes', 'Mentions'],
    this.allActivities = const [],
    this.unreadCount = 0,
    this.isLoading = false,
    this.errorMessage,
  });

  List<ActivityItemModel> get filteredActivities {
    if (selectedCategoryIndex == 0) return allActivities;
    final category = categories[selectedCategoryIndex].toLowerCase();
    return allActivities
        .where((a) => a.category.toLowerCase() == category)
        .toList();
  }

  ActivityState copyWith({
    int? selectedCategoryIndex,
    List<String>? categories,
    List<ActivityItemModel>? allActivities,
    int? unreadCount,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ActivityState(
      selectedCategoryIndex:
          selectedCategoryIndex ?? this.selectedCategoryIndex,
      categories: categories ?? this.categories,
      allActivities: allActivities ?? this.allActivities,
      unreadCount: unreadCount ?? this.unreadCount,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class ActivityController extends StateNotifier<ActivityState> {
  final Ref? _ref;
  final http.Client _httpClient;

  ActivityController([
    this._ref,
    http.Client? httpClient,
    bool autoFetch = true,
  ])  : _httpClient = httpClient ?? TivooHttpClient.instance,
        super(const ActivityState()) {
    if (autoFetch) {
      final token = _ref?.read(authControllerProvider).accessToken;
      if (token != null && token.isNotEmpty) {
        fetchNotifications(token: token);
      }
    }
  }

  Future<String?> _resolveToken([String? token]) async {
    if (token != null && token.isNotEmpty) return token;
    final stateToken = _ref?.read(authControllerProvider).accessToken;
    if (stateToken != null && stateToken.isNotEmpty) return stateToken;
    return SessionStorage.getAccessToken();
  }

  String? _absolutizeUrl(String? raw) {
    final clean = (raw ?? '').trim();
    if (clean.isEmpty) return null;
    if (clean.startsWith('/')) return '${ApiConfig.baseUrl}$clean';
    return clean;
  }

  Future<void> fetchNotifications({String? token}) async {
    final effectiveToken = await _resolveToken(token);
    if (effectiveToken == null || effectiveToken.isEmpty) {
      state = state.copyWith(isLoading: false);
      return;
    }

    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/notifications');
      final res = await _httpClient
          .get(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $effectiveToken',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && data['notifications'] is List) {
          final parsed = <ActivityItemModel>[];
          for (final raw in (data['notifications'] as List)) {
            if (raw is! Map<String, dynamic>) continue;
            final payload = raw['data'] is Map<String, dynamic>
                ? raw['data'] as Map<String, dynamic>
                : const <String, dynamic>{};
            final typeStr =
                raw['notificationType']?.toString().toLowerCase() ?? '';
            final type = _mapType(typeStr);

            final rawName = raw['actorName']?.toString().trim() ?? '';
            final payloadName = payload['actorName']?.toString().trim() ?? '';
            final username = raw['actorUsername']?.toString().trim() ??
                payload['actorUsername']?.toString().trim() ??
                payload['username']?.toString().trim() ??
                '';
            final actorName = rawName.isNotEmpty
                ? rawName
                : (payloadName.isNotEmpty
                    ? payloadName
                    : (username.isNotEmpty ? username : 'Tivoo user'));

            final avatarRaw = raw['actorAvatar']?.toString() ??
                payload['actorAvatar']?.toString();
            final avatar = _absolutizeUrl(avatarRaw);
            final qty = payload['quantity']?.toString().trim();

            parsed.add(
              ActivityItemModel(
                id: raw['id']?.toString() ?? '',
                type: type,
                rawType: typeStr,
                userName: actorName,
                actorId: raw['actorId']?.toString() ??
                    payload['userId']?.toString() ??
                    payload['requesterId']?.toString() ??
                    payload['hostId']?.toString(),
                actorUsername: username.isNotEmpty ? username : null,
                userAvatarUrl: avatar,
                title: raw['title']?.toString() ?? '',
                subtitle: raw['body']?.toString(),
                timeAgo: _formatTimeAgo(raw['createdAt']?.toString()),
                giftMultiplier:
                    (qty != null && qty.isNotEmpty) ? 'x$qty' : null,
                isLive: type == ActivityType.liveNow,
                isRead: raw['isRead'] == true,
                category: _categoryForType(type),
                videoId: payload['videoId']?.toString(),
                roomId: payload['roomId']?.toString(),
                battleId: payload['battleId']?.toString(),
                conversationId: payload['conversationId']?.toString(),
              ),
            );
          }

          final serverUnread = (data['unreadCount'] as num?)?.toInt() ??
              parsed.where((n) => !n.isRead).length;
          state = state.copyWith(
            allActivities: parsed,
            unreadCount: serverUnread,
            isLoading: false,
            clearError: true,
          );
          return;
        }
      }

      state = state.copyWith(
        isLoading: false,
        errorMessage: _extractError(res, 'Could not load notifications.'),
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _formatNetworkError(e),
      );
    }
  }

  Future<void> markAsRead(String notificationId) async {
    if (notificationId.isEmpty) return;

    final targetIndex =
        state.allActivities.indexWhere((item) => item.id == notificationId);
    final wasUnread =
        targetIndex != -1 && !state.allActivities[targetIndex].isRead;

    if (wasUnread) {
      final updatedList = state.allActivities
          .map((item) => item.id == notificationId
              ? item.copyWith(isRead: true)
              : item)
          .toList();
      state = state.copyWith(
        allActivities: updatedList,
        unreadCount: (state.unreadCount - 1).clamp(0, 999999),
      );
    }

    try {
      final token = await _resolveToken();
      if (token == null || token.isEmpty) return;
      final res = await _httpClient
          .post(
            Uri.parse(
              '${ApiConfig.baseUrl}/api/notifications/$notificationId/read',
            ),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['unreadCount'] is num) {
          state = state.copyWith(
            unreadCount: (decoded['unreadCount'] as num).toInt(),
          );
        }
      }
    } catch (_) {}
  }

  /// Marks all notifications read on the server via POST /api/notifications/read-all.
  /// When [preserveSessionHighlight] is true, server unread badge resets to 0
  /// immediately while visible rows retain their unread dot during the current view.
  Future<void> markAllAsRead({bool preserveSessionHighlight = false}) async {
    try {
      final token = await _resolveToken();
      if (token == null || token.isEmpty) return;
      final res = await _httpClient
          .post(
            Uri.parse('${ApiConfig.baseUrl}/api/notifications/read-all'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final nextUnread =
            (decoded is Map<String, dynamic> && decoded['unreadCount'] is num)
                ? (decoded['unreadCount'] as num).toInt()
                : 0;
        state = state.copyWith(
          unreadCount: nextUnread,
          allActivities: preserveSessionHighlight
              ? state.allActivities
              : state.allActivities
                  .map((a) => a.copyWith(isRead: true))
                  .toList(),
        );
      }
    } catch (_) {}
  }

  Future<void> registerDeviceToken(
    String fcmToken, {
    String platform = 'android',
  }) async {
    try {
      final token = await _resolveToken();
      if (token == null || token.isEmpty) return;
      final url = Uri.parse('${ApiConfig.baseUrl}/api/notifications/devices');
      await _httpClient
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'fcmToken': fcmToken,
              'platform': platform,
            }),
          )
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  ActivityType _mapType(String type) {
    if (type == 'follow_request') return ActivityType.followRequest;
    if (type == 'follow_request_accepted') return ActivityType.followAccepted;
    if (type == 'new_follower' || type.contains('follow')) {
      return ActivityType.follow;
    }
    if (type == 'video_tag' ||
        type == 'mention' ||
        type.contains('tag') ||
        type.contains('mention')) {
      return ActivityType.mention;
    }
    if (type == 'video_comment' || type.contains('comment')) {
      return ActivityType.comment;
    }
    if (type == 'video_like' || type.contains('like')) {
      return ActivityType.like;
    }
    if (type == 'gift_received' || type.contains('gift')) {
      return ActivityType.gift;
    }
    if (type.contains('live')) return ActivityType.liveNow;
    if (type.contains('family')) return ActivityType.familyJoinRequest;
    return ActivityType.milestone;
  }

  String _categoryForType(ActivityType type) {
    switch (type) {
      case ActivityType.liveNow:
      case ActivityType.wentLive:
        return 'Live';
      case ActivityType.follow:
      case ActivityType.followRequest:
      case ActivityType.followAccepted:
        return 'Following';
      case ActivityType.like:
        return 'Likes';
      case ActivityType.comment:
      case ActivityType.mention:
        return 'Mentions';
      default:
        return 'All';
    }
  }

  String _formatTimeAgo(String? iso) {
    if (iso == null || iso.isEmpty) return 'Just now';
    final dt = parseServerTime(iso);
    if (dt == null) return 'Just now';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  String _extractError(http.Response res, String fallback) {
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) {
        for (final key in const ['error', 'message']) {
          final raw = decoded[key]?.toString().trim() ?? '';
          if (raw.isNotEmpty && raw.toLowerCase() != 'null') return raw;
        }
        final detail = decoded['detail'];
        if (detail is String &&
            detail.trim().isNotEmpty &&
            detail.trim().toLowerCase() != 'null') {
          return detail.trim();
        }
      }
    } catch (_) {}
    if (res.statusCode >= 500) {
      return 'Server is temporarily unavailable. Please try again.';
    }
    return '$fallback (Error ${res.statusCode})';
  }

  String _formatNetworkError(Object error) {
    final str = error.toString().toLowerCase();
    if (str.contains('socketexception') ||
        str.contains('failed host lookup') ||
        str.contains('network is unreachable')) {
      return 'No internet connection. Please check your Wi-Fi or mobile data.';
    }
    if (str.contains('timeout') || str.contains('timed out')) {
      return 'Request timed out. Please try again.';
    }
    return 'Unable to connect to the server. Please try again.';
  }

  void selectCategory(int index) {
    if (state.selectedCategoryIndex != index) {
      state = state.copyWith(selectedCategoryIndex: index);
    }
  }
}

final activityControllerProvider =
    StateNotifierProvider<ActivityController, ActivityState>((ref) {
  return ActivityController(ref);
});
