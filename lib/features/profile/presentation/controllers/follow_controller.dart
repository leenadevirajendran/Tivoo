import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../../../../core/config/api_config.dart';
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

  FollowController([this._ref]) : super({});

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
  }) {
    if (state.containsKey(userId)) {
      return state[userId]!;
    }

    final initialStatus = (initialFollowing == true)
        ? FollowStatus.following
        : FollowStatus.notFollowing;

    final baseCount = initialFollowers ?? 0;

    return FollowRelationship(
      userId: userId,
      userName: defaultName ?? 'Creator',
      userAvatar: defaultAvatar ?? '',
      status: initialStatus,
      theyFollowMe: false,
      followerCount: initialStatus == FollowStatus.following ? baseCount + 1 : baseCount,
    );
  }

  /// Taps [Follow]: Calls backend POST /api/follows/{user_id}.
  Future<void> sendFollowRequest(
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

    // Optimistic UI update
    final optimistic = previous.copyWith(
      status: FollowStatus.requested,
      requestedAt: DateTime.now(),
      userName: targetName ?? previous.userName,
      userAvatar: targetAvatar ?? previous.userAvatar,
    );
    state = {...state, userId: optimistic};
    onStatusNotify?.call('Sending follow request...');

    try {
      final token = await _getToken();
      final url = Uri.parse('${ApiConfig.baseUrl}/api/follows/$userId');
      final res = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200 || res.statusCode == 201) {
        final data = jsonDecode(res.body);
        final serverRel = FollowRelationship.fromJson(data);
        state = {...state, userId: serverRel};
        if (serverRel.status == FollowStatus.following || serverRel.status == FollowStatus.mutual) {
          _ref?.read(profileControllerProvider.notifier).modifyFollowing(1);
          onStatusNotify?.call('Following ${serverRel.userName}!');
        } else {
          onStatusNotify?.call('Follow request sent ⏳');
        }
      } else {
        // Rollback on server error
        state = {...state, userId: previous};
        String msg = 'Failed to follow';
        try {
          final errBody = jsonDecode(res.body);
          if (errBody is Map && errBody['detail'] != null) {
            msg = errBody['detail'].toString();
          }
        } catch (_) {}
        onStatusNotify?.call(msg);
      }
    } catch (_) {
      state = {...state, userId: previous};
      onStatusNotify?.call('Network error. Could not follow.');
    }
  }

  /// Taps [Requested]: Cancels the pending request via backend DELETE /api/follows/{user_id}.
  Future<void> cancelFollowRequest(
    String userId, {
    void Function(String message)? onStatusNotify,
  }) async {
    await unfollow(userId, onStatusNotify: onStatusNotify);
  }

  /// Taps [Following]: Unfollows via backend DELETE /api/follows/{user_id}.
  Future<void> unfollow(
    String userId, {
    void Function(String message)? onStatusNotify,
  }) async {
    final previous = state[userId] ?? getRelationship(userId);
    final wasFollowing = previous.isFollowingOrMutual;

    // Optimistic UI update
    final optimistic = previous.copyWith(
      status: FollowStatus.notFollowing,
      followerCount: (previous.followerCount - 1).clamp(0, 9999999),
      followedAt: null,
      requestedAt: null,
    );
    state = {...state, userId: optimistic};
    if (wasFollowing) {
      _ref?.read(profileControllerProvider.notifier).modifyFollowing(-1);
    }
    onStatusNotify?.call('Unfollowing...');

    try {
      final token = await _getToken();
      final url = Uri.parse('${ApiConfig.baseUrl}/api/follows/$userId');
      final res = await http.delete(
        url,
        headers: {
          'Content-Type': 'application/json',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200 || res.statusCode == 204) {
        if (res.body.isNotEmpty) {
          final data = jsonDecode(res.body);
          final serverRel = FollowRelationship.fromJson(data);
          state = {...state, userId: serverRel};
        }
        onStatusNotify?.call('Unfollowed ${previous.userName}');
      } else {
        // Rollback
        state = {...state, userId: previous};
        if (wasFollowing) {
          _ref?.read(profileControllerProvider.notifier).modifyFollowing(1);
        }
        onStatusNotify?.call('Failed to unfollow');
      }
    } catch (_) {
      state = {...state, userId: previous};
      if (wasFollowing) {
        _ref?.read(profileControllerProvider.notifier).modifyFollowing(1);
      }
      onStatusNotify?.call('Network error. Could not unfollow.');
    }
  }

  /// Accepts an incoming follow request via backend POST /api/follows/{requester_id}/accept.
  Future<void> acceptRequest(
    String userId, {
    void Function(String message)? onStatusNotify,
  }) async {
    try {
      final token = await _getToken();
      final url = Uri.parse('${ApiConfig.baseUrl}/api/follows/$userId/accept');
      final res = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final serverRel = FollowRelationship.fromJson(data);
        state = {...state, userId: serverRel};
        onStatusNotify?.call('Accepted follow request from ${serverRel.userName}');
      } else {
        onStatusNotify?.call('Failed to accept request');
      }
    } catch (_) {
      onStatusNotify?.call('Network error. Could not accept request.');
    }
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
