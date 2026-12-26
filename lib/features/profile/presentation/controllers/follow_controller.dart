import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../explore/presentation/controllers/posts_controller.dart';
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

  /// Blocks a user via POST /api/follows/{user_id}/block. Follows end in both directions.
  Future<bool> blockUser(
    String userId, {
    void Function(String message)? onStatusNotify,
  }) =>
      _setBlocked(userId, true, onStatusNotify);

  /// Removes a block via DELETE /api/follows/{user_id}/block.
  Future<bool> unblockUser(
    String userId, {
    void Function(String message)? onStatusNotify,
  }) =>
      _setBlocked(userId, false, onStatusNotify);

  Future<bool> _setBlocked(
    String userId,
    bool block,
    void Function(String message)? onStatusNotify,
  ) async {
    try {
      final token = await _getToken();
      if (token == null || token.isEmpty) {
        onStatusNotify?.call('Please log in first.');
        return false;
      }
      final url = Uri.parse('${ApiConfig.baseUrl}/api/follows/${Uri.encodeComponent(userId)}/block');
      final headers = {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };
      final res = await (block
              ? _httpClient.post(url, headers: headers)
              : _httpClient.delete(url, headers: headers))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        onStatusNotify?.call(
          _extractError(res, block ? 'Could not block user.' : 'Could not unblock user.'),
        );
        return false;
      }
      final rel = FollowRelationship.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
      if (!mounted) return true;
      state = {...state, userId: rel};
      final ref = _ref;
      if (ref != null) {
        ref.read(profileControllerProvider.notifier).fetchMyProfile();
        if (block && ref.exists(postsControllerProvider)) {
          ref.read(postsControllerProvider.notifier).hideAuthor(userId);
        }
      }
      onStatusNotify?.call('${block ? 'Blocked' : 'Unblocked'} ${rel.displayName}');
      return true;
    } catch (e) {
      onStatusNotify?.call(_formatNetworkError(e));
      return false;
    }
  }

  /// Adds or removes someone you follow from Close Friends (saved on the server).
  Future<bool> toggleCloseFriend(
    String userId, {
    void Function(String message)? onStatusNotify,
  }) {
    final current = state[userId] ?? getRelationship(userId);
    final enabled = !current.isCloseFriend;
    return _setFlag(
      userId,
      path: 'close-friend',
      enabled: enabled,
      optimistic: current.copyWith(isCloseFriend: enabled),
      previous: current,
      onStatusNotify: onStatusNotify,
      doneMessage: enabled
          ? 'Added ${current.displayName} to Close Friends'
          : 'Removed ${current.displayName} from Close Friends',
    );
  }

  /// Mutes or unmutes someone you follow (saved on the server): their posts leave your
  /// feeds and you aren't alerted when they go live.
  Future<bool> toggleMute(
    String userId, {
    void Function(String message)? onStatusNotify,
  }) async {
    final current = state[userId] ?? getRelationship(userId);
    final enabled = !current.isMuted;
    final ok = await _setFlag(
      userId,
      path: 'mute',
      enabled: enabled,
      optimistic: current.copyWith(isMuted: enabled),
      previous: current,
      onStatusNotify: onStatusNotify,
      doneMessage: enabled ? 'Muted ${current.displayName}' : 'Unmuted ${current.displayName}',
    );
    if (ok && enabled && _ref != null && _ref.exists(postsControllerProvider)) {
      _ref.read(postsControllerProvider.notifier).hideAuthor(userId);
    }
    return ok;
  }

  Future<bool> _setFlag(
    String userId, {
    required String path,
    required bool enabled,
    required FollowRelationship optimistic,
    required FollowRelationship previous,
    required String doneMessage,
    void Function(String message)? onStatusNotify,
  }) async {
    state = {...state, userId: optimistic};
    try {
      final token = await _getToken();
      if (token == null || token.isEmpty) {
        state = {...state, userId: previous};
        onStatusNotify?.call('Please log in first.');
        return false;
      }
      final res = await _httpClient
          .put(
            Uri.parse('${ApiConfig.baseUrl}/api/follows/$userId/$path'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'enabled': enabled}),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic>) {
          state = {...state, userId: FollowRelationship.fromJson(data)};
        }
        onStatusNotify?.call(doneMessage);
        return true;
      }
      state = {...state, userId: previous};
      onStatusNotify?.call(_extractError(res, 'Could not save that change.'));
      return false;
    } catch (e) {
      state = {...state, userId: previous};
      onStatusNotify?.call(_formatNetworkError(e));
      return false;
    }
  }

  /// Your Close Friends list from the server.
  Future<List<FollowRelationship>> fetchCloseFriends() async {
    final token = await _getToken();
    if (token == null || token.isEmpty) return const [];
    final res = await _httpClient
        .get(
          Uri.parse('${ApiConfig.baseUrl}/api/follows/close-friends'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception(_extractError(res, 'Could not load Close Friends.'));
    }
    final data = jsonDecode(res.body);
    final items = (data is Map<String, dynamic> ? data['items'] as List? : null) ?? const [];
    final list = items.whereType<Map<String, dynamic>>().map(FollowRelationship.fromJson).toList();
    seedRelationships(list);
    return list;
  }
}

/// Shared provider for global follow relationships.
final followControllerProvider =
    StateNotifierProvider<FollowController, Map<String, FollowRelationship>>((ref) {
  return FollowController(ref);
});
