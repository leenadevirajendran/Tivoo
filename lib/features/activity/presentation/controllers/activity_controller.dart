import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../../core/services/tivoo_websocket_service.dart';
import '../../../profile/presentation/controllers/follow_requests_controller.dart';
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

  /// The newest notification that arrived live (for the in-app banner) and a counter
  /// that changes every time one arrives.
  final ActivityItemModel? live;
  final int liveId;

  const ActivityState({
    this.selectedCategoryIndex = 0,
    this.categories = const ['All', 'Live', 'Following', 'Likes', 'Mentions'],
    this.allActivities = const [],
    this.unreadCount = 0,
    this.isLoading = false,
    this.errorMessage,
    this.live,
    this.liveId = 0,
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
    ActivityItemModel? live,
    int? liveId,
  }) {
    return ActivityState(
      selectedCategoryIndex:
          selectedCategoryIndex ?? this.selectedCategoryIndex,
      categories: categories ?? this.categories,
      allActivities: allActivities ?? this.allActivities,
      unreadCount: unreadCount ?? this.unreadCount,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      live: live ?? this.live,
      liveId: liveId ?? this.liveId,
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
        if (_ref != null) connectLive(token);
      }
    }
  }

  TivooWebSocketClient? _socket;
  String? _socketToken;
  bool _wasDisconnected = false;

  /// Listens on the user channel for `notification` events (backend/docs/events.md), so
  /// new likes, follows, comments and gifts appear without refreshing.
  void connectLive(String? token) {
    if (token == _socketToken && _socket != null) return;
    _socket?.dispose();
    _socket = null;
    _socketToken = token;
    _wasDisconnected = false;
    if (token == null || token.isEmpty) return;
    _socket = TivooWebSocketClient(
      path: '/ws/dm',
      token: token,
      onEvent: (event, data) {
        if (event == 'notification' && data is Map<String, dynamic>) {
          receiveLive(data);
        }
      },
      onConnectionChanged: (connected) {
        if (!connected) {
          _wasDisconnected = true;
        } else if (_wasDisconnected) {
          // Back online: pick up anything sent while the connection was down.
          _wasDisconnected = false;
          fetchNotifications(silent: true);
        }
      },
    );
  }

  /// The user signed in, out or switched accounts.
  void onTokenChanged(String? token) {
    if (token == null || token.isEmpty) {
      connectLive(null);
      state = const ActivityState();
      return;
    }
    connectLive(token);
    fetchNotifications(token: token);
  }

  /// One notification pushed by the server: newest first, badge goes up.
  void receiveLive(Map<String, dynamic> raw) {
    final item = _parseItem(raw);
    if (item.id.isEmpty || state.allActivities.any((a) => a.id == item.id)) return;
    // Follow requests live in the "Follow requests" row, not in the list or the badge.
    if (item.type == ActivityType.followRequest) {
      state = state.copyWith(live: item, liveId: state.liveId + 1);
      _ref?.read(followRequestsProvider.notifier).fetchRequests(silent: true);
      return;
    }
    state = state.copyWith(
      allActivities: [item, ...state.allActivities],
      unreadCount: item.isRead ? state.unreadCount : state.unreadCount + 1,
      live: item,
      liveId: state.liveId + 1,
    );
    if (item.type == ActivityType.followRequest && _ref != null) {
      _ref.read(followRequestsProvider.notifier).fetchRequests(silent: true);
    }
  }

  @override
  void dispose() {
    _socket?.dispose();
    super.dispose();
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

  Future<void> fetchNotifications({String? token, bool silent = false}) async {
    final effectiveToken = await _resolveToken(token);
    if (effectiveToken == null || effectiveToken.isEmpty) {
      state = state.copyWith(isLoading: false);
      return;
    }

    if (!silent) state = state.copyWith(isLoading: true, clearError: true);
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
          final parsed = <ActivityItemModel>[
            for (final raw in (data['notifications'] as List))
              if (raw is Map<String, dynamic>) _parseItem(raw),
          ]..removeWhere((n) => n.type == ActivityType.followRequest);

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

  /// Hides one notification (DELETE /api/notifications/{id}). It disappears at once and
  /// comes back if the server says no. Returns true when it was removed.
  Future<bool> hideNotification(String notificationId) async {
    if (notificationId.isEmpty) return false;
    final before = state;
    state = state.copyWith(
      allActivities: [
        for (final a in state.allActivities)
          if (a.id != notificationId) a,
      ],
    );
    final ok = await _sendHide('/api/notifications/$notificationId');
    if (!ok && mounted) {
      state = state.copyWith(allActivities: before.allActivities, unreadCount: before.unreadCount);
    }
    return ok;
  }

  /// Clear all (DELETE /api/notifications). Returns true when the list was cleared.
  Future<bool> clearAll() async {
    final before = state;
    state = state.copyWith(allActivities: const [], unreadCount: 0);
    final ok = await _sendHide('/api/notifications');
    if (!ok && mounted) {
      state = state.copyWith(allActivities: before.allActivities, unreadCount: before.unreadCount);
    }
    return ok;
  }

  Future<bool> _sendHide(String path) async {
    try {
      final token = await _resolveToken();
      if (token == null || token.isEmpty) return false;
      final res = await _httpClient.delete(
        Uri.parse('${ApiConfig.baseUrl}$path'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return false;
      final decoded = jsonDecode(res.body);
      if (mounted && decoded is Map<String, dynamic> && decoded['unreadCount'] is num) {
        state = state.copyWith(unreadCount: (decoded['unreadCount'] as num).toInt());
      }
      return true;
    } catch (_) {
      return false;
    }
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

  /// One server notification (`NotificationResponse`) as a list row.
  ActivityItemModel _parseItem(Map<String, dynamic> raw) {
    final payload = raw['data'] is Map<String, dynamic>
        ? raw['data'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final typeStr = raw['notificationType']?.toString().toLowerCase() ?? '';
    final type = _mapType(typeStr);

    final rawName = raw['actorName']?.toString().trim() ?? '';
    final payloadName = payload['actorName']?.toString().trim() ?? '';
    final rawUsername = raw['actorUsername']?.toString().trim() ?? '';
    final username = rawUsername.isNotEmpty
        ? rawUsername
        : (payload['actorUsername']?.toString().trim() ??
            payload['username']?.toString().trim() ??
            '');
    final actorName = rawName.isNotEmpty
        ? rawName
        : (payloadName.isNotEmpty
            ? payloadName
            : (username.isNotEmpty ? username : 'Tivoo user'));

    final avatarRaw = raw['actorAvatar']?.toString() ?? payload['actorAvatar']?.toString();
    final avatar = _absolutizeUrl(avatarRaw);
    final qty = payload['quantity']?.toString().trim();
    return ActivityItemModel(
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
      createdAt: parseServerTime(raw['createdAt']),
      giftMultiplier: (qty != null && qty.isNotEmpty) ? 'x$qty' : null,
      isLive: type == ActivityType.liveNow,
      isRead: raw['isRead'] == true,
      category: _categoryForType(type),
      videoId: payload['videoId']?.toString(),
      roomId: payload['roomId']?.toString(),
      battleId: payload['battleId']?.toString(),
      conversationId: payload['conversationId']?.toString(),
    );
  }

  ActivityType _mapType(String type) {
    if (type == 'chat_room_invite') return ActivityType.roomInvite;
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
  final controller = ActivityController(ref);
  // Reconnect and reload when the user signs in, out or switches accounts.
  ref.listen<String?>(
    authControllerProvider.select((s) => s.accessToken),
    (previous, next) {
      if (previous != next) controller.onTokenChanged(next);
    },
  );
  return controller;
});
