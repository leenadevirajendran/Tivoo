import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/models/follow_relationship.dart';
import 'profile_controller.dart';

/// Centralized state manager for follow relationships synchronized with backend APIs.
///
/// Implements the 3 states:
/// - Follow ([FollowStatus.notFollowing])
/// - Requested ([FollowStatus.requested])
/// - Following ([FollowStatus.following] / [FollowStatus.mutual])
class FollowController extends StateNotifier<Map<String, FollowRelationship>> {
  final Ref? _ref;
  final http.Client _httpClient;

  FollowController([this._ref, http.Client? httpClient])
      : _httpClient = httpClient ?? TivooHttpClient.instance,
        super({});

  Future<String?> _getToken() async {
    String? token = _ref?.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) {
      token = await SessionStorage.getAccessToken();
    }
    return token;
  }

  /// Pure, non-mutating query for the relationship state of [userId].
  FollowRelationship getRelationship(
    String userId, {
    String? defaultName,
    String? defaultAvatar,
    int? initialFollowers,
    bool? initialFollowing,
    String? initialFollowStatus,
  }) {
    if (state.containsKey(userId)) {
      return state[userId]!;
    }

    final initialStatus = initialFollowStatus != null
        ? parseFollowStatus(initialFollowStatus)
        : (initialFollowing == true
            ? FollowStatus.following
            : FollowStatus.notFollowing);

    return FollowRelationship(
      userId: userId,
      userName: defaultName ?? '',
      userFullName: defaultName ?? '',
      userAvatar: defaultAvatar ?? '',
      status: initialStatus,
      theyFollowMe: false,
      followerCount: initialFollowers ?? 0,
    );
  }

  /// Seeds relationship state from server-returned lists or profile lookups.
  void seedRelationships(List<FollowRelationship> items) {
    if (items.isEmpty) return;
    final next = {...state};
    for (final item in items) {
      if (item.userId.isNotEmpty) {
        next[item.userId] = item;
      }
    }
    state = next;
  }

  /// Taps [Follow]: Calls backend POST /api/follows/{user_id} and waits for the
  /// authoritative server status ("following" or "requested") before updating UI/counts.
  Future<FollowRelationship?> sendFollowRequest(
    String userId, {
    String? targetName,
    String? targetAvatar,
    int? initialFollowers,
    void Function(String message)? onStatusNotify,
  }) async {
    final previous = getRelationship(
      userId,
      defaultName: targetName,
      defaultAvatar: targetAvatar,
      initialFollowers: initialFollowers,
    );
    final wasFollowing = previous.isFollowingOrMutual;

    try {
      final token = await _getToken();
      if (token == null || token.isEmpty) {
        onStatusNotify?.call('Please log in to follow users.');
        return null;
      }

      final url = Uri.parse('${ApiConfig.baseUrl}/api/follows/$userId');
      final res = await _httpClient
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200 || res.statusCode == 201) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          final serverRel = FollowRelationship.fromJson(data);
          state = {...state, userId: serverRel};
          if (!wasFollowing && serverRel.isFollowingOrMutual) {
            _ref?.read(profileControllerProvider.notifier).modifyFollowing(1);
          }
          _ref?.read(profileControllerProvider.notifier).fetchMyProfile();
          onStatusNotify?.call(
            serverRel.isFollowingOrMutual
                ? 'Following ${serverRel.displayName}'
                : 'Follow request sent',
          );
          return serverRel;
        }
      }

      onStatusNotify?.call(_extractError(res, 'Could not follow user.'));
      return null;
    } catch (e) {
      onStatusNotify?.call(_formatNetworkError(e));
      return null;
    }
  }

  /// Taps [Requested]: Cancels the pending request via backend DELETE /api/follows/{user_id}.
  Future<bool> cancelFollowRequest(
    String userId, {
    void Function(String message)? onStatusNotify,
  }) async {
    return unfollow(userId, onStatusNotify: onStatusNotify);
  }

  /// Taps [Following] / [Requested]: Unfollows or cancels request via DELETE /api/follows/{user_id}.
  Future<bool> unfollow(
    String userId, {
    void Function(String message)? onStatusNotify,
  }) async {
    final previous = state[userId] ?? getRelationship(userId);
    final wasFollowing = previous.isFollowingOrMutual;
    final wasRequested = previous.isRequested;

    try {
      final token = await _getToken();
      if (token == null || token.isEmpty) {
        onStatusNotify?.call('Please log in first.');
        return false;
      }

      final url = Uri.parse('${ApiConfig.baseUrl}/api/follows/$userId');
      final res = await _httpClient
          .delete(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200 || res.statusCode == 204) {
        if (res.body.isNotEmpty) {
          final data = jsonDecode(res.body);
          if (data is Map<String, dynamic>) {
            final serverRel = FollowRelationship.fromJson(data);
            state = {...state, userId: serverRel};
          }
        } else {
          state = {
            ...state,
            userId: previous.copyWith(
              status: FollowStatus.notFollowing,
              followerCount: wasFollowing
                  ? (previous.followerCount - 1).clamp(0, 9999999)
                  : previous.followerCount,
            ),
          };
        }
        if (wasFollowing) {
          _ref?.read(profileControllerProvider.notifier).modifyFollowing(-1);
        }
        _ref?.read(profileControllerProvider.notifier).fetchMyProfile();
        onStatusNotify?.call(
          wasRequested
              ? 'Follow request cancelled'
              : 'Unfollowed ${previous.displayName}',
        );
        return true;
      }

      onStatusNotify?.call(_extractError(res, 'Could not unfollow user.'));
      return false;
    } catch (e) {
      onStatusNotify?.call(_formatNetworkError(e));
      return false;
    }
  }

  /// Accepts an incoming follow request via backend POST /api/follows/{requester_id}/accept.
  Future<bool> acceptRequest(
    String requesterId, {
    void Function(String message)? onStatusNotify,
  }) async {
    try {
      final token = await _getToken();
      if (token == null || token.isEmpty) {
        onStatusNotify?.call('Please log in first.');
        return false;
      }

      final url = Uri.parse('${ApiConfig.baseUrl}/api/follows/$requesterId/accept');
      final res = await _httpClient
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          final serverRel = FollowRelationship.fromJson(data);
          state = {...state, requesterId: serverRel};
          _ref?.read(profileControllerProvider.notifier).modifyFollowers(1);
          _ref?.read(profileControllerProvider.notifier).fetchMyProfile();
          onStatusNotify?.call('Accepted ${serverRel.displayName}');
          return true;
        }
      }
      onStatusNotify?.call(_extractError(res, 'Could not accept request.'));
      return false;
    } catch (e) {
      onStatusNotify?.call(_formatNetworkError(e));
      return false;
    }
  }

  /// Declines an incoming follow request via backend POST /api/follows/{requester_id}/decline.
  Future<bool> declineRequest(
    String requesterId, {
    void Function(String message)? onStatusNotify,
  }) async {
    try {
      final token = await _getToken();
      if (token == null || token.isEmpty) {
        onStatusNotify?.call('Please log in first.');
        return false;
      }

      final url = Uri.parse('${ApiConfig.baseUrl}/api/follows/$requesterId/decline');
      final res = await _httpClient
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          final serverRel = FollowRelationship.fromJson(data);
          state = {...state, requesterId: serverRel};
        }
        onStatusNotify?.call('Request declined');
        return true;
      }
      onStatusNotify?.call(_extractError(res, 'Could not decline request.'));
      return false;
    } catch (e) {
      onStatusNotify?.call(_formatNetworkError(e));
      return false;
    }
  }

  /// Removes a follower from own account via DELETE /api/follows/followers/{follower_id}.
  Future<bool> removeFollower(
    String followerId, {
    void Function(String message)? onStatusNotify,
  }) async {
    try {
      final token = await _getToken();
      if (token == null || token.isEmpty) {
        onStatusNotify?.call('Please log in first.');
        return false;
      }

      final url = Uri.parse('${ApiConfig.baseUrl}/api/follows/followers/$followerId');
      final res = await _httpClient
          .delete(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          final serverRel = FollowRelationship.fromJson(data);
          state = {...state, followerId: serverRel};
          _ref?.read(profileControllerProvider.notifier).modifyFollowers(-1);
          _ref?.read(profileControllerProvider.notifier).fetchMyProfile();
          onStatusNotify?.call('Removed ${serverRel.displayName}');
          return true;
        }
      }
      onStatusNotify?.call(_extractError(res, 'Could not remove follower.'));
      return false;
    } catch (e) {
      onStatusNotify?.call(_formatNetworkError(e));
      return false;
    }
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
        if (detail is List && detail.isNotEmpty) {
          final first = detail.first;
          if (first is Map && first['msg'] != null) {
            return first['msg'].toString();
          }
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

  /// Blocks a user.
  void blockUser(
    String userId, {
    void Function(String message)? onStatusNotify,
  }) {
    final current = state[userId] ?? getRelationship(userId);
    final wasFollowing = current.isFollowingOrMutual;

    final updated = current.copyWith(
      status: FollowStatus.blocked,
      followerCount: wasFollowing ? (current.followerCount - 1).clamp(0, 9999999) : current.followerCount,
    );

    state = {...state, userId: updated};

    if (wasFollowing && _ref != null) {
      _ref.read(profileControllerProvider.notifier).modifyFollowing(-1);
    }

    onStatusNotify?.call('Blocked ${updated.userName}');
  }

  /// Unblocks a user.
  void unblockUser(
    String userId, {
    void Function(String message)? onStatusNotify,
  }) {
    final current = state[userId] ?? getRelationship(userId);

    final updated = current.copyWith(
      status: FollowStatus.notFollowing,
    );

    state = {...state, userId: updated};
    onStatusNotify?.call('Unblocked ${current.userName}');
  }

  /// Toggles close friends status.
  void toggleCloseFriend(String userId) {
    final current = state[userId] ?? getRelationship(userId);
    state = {
      ...state,
      userId: current.copyWith(isCloseFriend: !current.isCloseFriend),
    };
  }

  /// Toggles notifications / mute.
  void toggleMute(String userId) {
    final current = state[userId] ?? getRelationship(userId);
    state = {
      ...state,
      userId: current.copyWith(isMuted: !current.isMuted),
    };
  }
}

/// Shared provider for global follow relationships.
final followControllerProvider =
    StateNotifierProvider<FollowController, Map<String, FollowRelationship>>((ref) {
  return FollowController(ref);
});
