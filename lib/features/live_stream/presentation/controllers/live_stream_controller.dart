import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../../../../core/config/api_config.dart';
import '../../../../core/services/session_storage.dart';
import '../../../../core/services/tivoo_websocket_service.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';
import '../../domain/models/gift_item.dart';
import '../../domain/models/live_comment.dart';

class LiveStreamState {
  final List<LiveComment> comments;
  final int likesCount;
  final int commentsCount;
  final int viewerCount;
  final bool isLiked;
  final bool isFollowing;
  final bool isWsConnected;

  const LiveStreamState({
    required this.comments,
    this.likesCount = 0,
    this.commentsCount = 0,
    this.viewerCount = 1,
    this.isLiked = false,
    this.isFollowing = false,
    this.isWsConnected = false,
  });

  String get formattedLikes {
    if (likesCount >= 1000) {
      return '${(likesCount / 1000).toStringAsFixed(1)}K';
    }
    return likesCount.toString();
  }

  String get formattedComments {
    return commentsCount.toString();
  }

  String get formattedViewers {
    if (viewerCount >= 1000) {
      return '${(viewerCount / 1000).toStringAsFixed(1)}K';
    }
    return viewerCount.toString();
  }

  LiveStreamState copyWith({
    List<LiveComment>? comments,
    int? likesCount,
    int? commentsCount,
    int? viewerCount,
    bool? isLiked,
    bool? isFollowing,
    bool? isWsConnected,
  }) {
    return LiveStreamState(
      comments: comments ?? this.comments,
      likesCount: likesCount ?? this.likesCount,
      commentsCount: commentsCount ?? this.commentsCount,
      viewerCount: viewerCount ?? this.viewerCount,
      isLiked: isLiked ?? this.isLiked,
      isFollowing: isFollowing ?? this.isFollowing,
      isWsConnected: isWsConnected ?? this.isWsConnected,
    );
  }
}

class LiveStreamController extends StateNotifier<LiveStreamState> {
  final Ref? _ref;
  final String? streamId;
  TivooWebSocketClient? _wsClient;
  bool _isCommentsPaused = false;
  bool get isCommentsPaused => _isCommentsPaused;

  LiveStreamController([this._ref, this.streamId]) : super(const LiveStreamState(comments: [])) {
    if (streamId != null && streamId!.isNotEmpty) {
      _initLiveChat();
    }
  }

  Future<String?> _getToken() async {
    String? token = _ref?.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) {
      token = await SessionStorage.getAccessToken();
    }
    return token;
  }

  Future<void> _initLiveChat() async {
    final roomId = streamId!;
    final token = await _getToken();

    // 1. Fetch real historical messages from MySQL
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/chat/live/$roomId/messages?limit=50');
      final res = await http.get(url).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && data['messages'] is List) {
          final history = (data['messages'] as List)
              .map((m) => LiveComment.fromJson(m as Map<String, dynamic>, baseUrl: ApiConfig.baseUrl))
              .toList();
          if (mounted) {
            state = state.copyWith(
              comments: history,
              commentsCount: history.length,
            );
          }
        }
      }
    } catch (_) {}

    // 2. Connect real WebSocket channel /ws/live/{room_id}
    _wsClient = TivooWebSocketClient(
      path: '/ws/live/$roomId',
      token: token,
      onEvent: (event, data) {
        if (!mounted || _isCommentsPaused) return;

        if (event == 'live.message' && data is Map<String, dynamic>) {
          final comment = LiveComment.fromJson(data, baseUrl: ApiConfig.baseUrl);
          // Prevent duplicates
          if (!state.comments.any((c) => c.id == comment.id)) {
            state = state.copyWith(
              comments: [...state.comments, comment],
              commentsCount: state.commentsCount + 1,
            );
          }
        } else if (event == 'live.viewer_count' && data is Map<String, dynamic>) {
          final count = (data['count'] as num?)?.toInt() ?? state.viewerCount;
          state = state.copyWith(viewerCount: count);
        } else if (event == 'live.like') {
          state = state.copyWith(likesCount: state.likesCount + 1);
        }
      },
      onConnectionChanged: (connected) {
        if (mounted) {
          state = state.copyWith(isWsConnected: connected);
        }
      },
    );
  }

  void pauseIncomingComments() {
    _isCommentsPaused = true;
  }

  void resumeIncomingComments() {
    _isCommentsPaused = false;
  }

  void deleteComment(String commentId) {
    final updatedList = state.comments.where((c) => c.id != commentId).toList();
    state = state.copyWith(
      comments: updatedList,
      commentsCount: (state.commentsCount - 1).clamp(0, 9999999),
    );
  }

  void reportComment(String commentId) {
    final updatedList = state.comments.map((c) {
      if (c.id == commentId) {
        return c.copyWith(
          message: 'This comment has been reported',
          isReported: true,
        );
      }
      return c;
    }).toList();
    state = state.copyWith(comments: updatedList);
  }

  void blockUser(String userName) {
    final updatedList = state.comments.where((c) => c.userName != userName).toList();
    state = state.copyWith(comments: updatedList);
  }

  /// Sends a real live stream comment over WebSocket and persists via REST if needed.
  Future<void> addUserComment(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final profile = _ref?.read(profileControllerProvider).profile;
    final userName = (profile != null && profile.username.isNotEmpty) ? profile.username : 'You';
    final userAvatar = profile?.avatarUrl;

    final tempId = 'temp_${DateTime.now().millisecondsSinceEpoch}';
    final userComment = LiveComment(
      id: tempId,
      userName: userName,
      userAvatarUrl: userAvatar,
      message: trimmed,
      timestamp: DateTime.now(),
      type: LiveCommentType.chat,
    );

    state = state.copyWith(
      comments: [...state.comments, userComment],
      commentsCount: state.commentsCount + 1,
    );

    // 1. Try WebSocket
    final sentViaWs = _wsClient?.send({
      'type': 'chat',
      'content': trimmed,
      'colorHex': '#FFFFFF',
    }) ?? false;

    // 2. If WS offline, send via REST API POST /api/chat/live/{room_id}/messages
    if (!sentViaWs && streamId != null) {
      try {
        final token = await _getToken();
        final url = Uri.parse('${ApiConfig.baseUrl}/api/chat/live/$streamId/messages');
        await http.post(
          url,
          headers: {
            'Content-Type': 'application/json',
            if (token != null) 'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'messageType': 'chat',
            'content': trimmed,
            'colorHex': '#FFFFFF',
          }),
        ).timeout(const Duration(seconds: 10));
      } catch (_) {}
    }
  }

  void toggleLike() {
    final newIsLiked = !state.isLiked;
    state = state.copyWith(
      isLiked: newIsLiked,
      likesCount: state.likesCount + (newIsLiked ? 1 : -1),
    );
    _dispatchLike();
  }

  void incrementLikesQuickTap() {
    state = state.copyWith(
      likesCount: state.likesCount + 1,
      isLiked: true,
    );
    _dispatchLike();
  }

  void _dispatchLike() {
    _wsClient?.send({'type': 'heart', 'content': 'heart'});
    if (streamId != null) {
      () async {
        try {
          final token = await _getToken();
          final url = Uri.parse('${ApiConfig.baseUrl}/api/live/rooms/$streamId/like');
          await http.post(
            url,
            headers: {
              'Content-Type': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
          ).timeout(const Duration(seconds: 10));
        } catch (_) {}
      }();
    }
  }

  void toggleFollow() {
    state = state.copyWith(isFollowing: !state.isFollowing);
  }

  void sendGift(GiftItem gift) {
    final giftComment = LiveComment(
      id: 'gift_${DateTime.now().millisecondsSinceEpoch}',
      userName: 'You',
      message: 'Sent ${gift.name} ${gift.icon} (+${gift.diamonds}💎)',
      timestamp: DateTime.now(),
      type: LiveCommentType.gift,
    );

    final updatedList = List<LiveComment>.from(state.comments)..add(giftComment);
    state = state.copyWith(
      comments: updatedList,
      likesCount: state.likesCount + (gift.diamonds * 2),
      commentsCount: state.commentsCount + 1,
    );

    _wsClient?.send({
      'type': 'gift',
      'giftId': gift.id,
      'giftName': gift.name,
      'diamonds': gift.diamonds,
    });
  }

  @override
  void dispose() {
    _wsClient?.dispose();
    super.dispose();
  }
}

final liveStreamControllerProvider = StateNotifierProvider.autoDispose
    .family<LiveStreamController, LiveStreamState, String>((ref, streamId) {
  return LiveStreamController(ref, streamId);
});
