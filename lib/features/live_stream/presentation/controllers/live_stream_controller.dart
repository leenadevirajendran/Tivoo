import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../../core/services/tivoo_websocket_service.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../gift/gift_options.dart';
import '../../domain/models/live_comment.dart';

class LiveGiftEvent {
  final String transactionId;
  final GiftItem gift;
  final String senderId;
  final String senderName;
  final int quantity;
  final int totalCoins;

  const LiveGiftEvent({
    required this.transactionId,
    required this.gift,
    required this.senderId,
    required this.senderName,
    this.quantity = 1,
    this.totalCoins = 0,
  });
}

class LiveStreamState {
  final List<LiveComment> comments;
  final int likesCount;
  final int commentsCount;
  final int viewerCount;
  final bool isLiked;
  final bool isFollowing;
  final bool isWsConnected;
  final bool isRoomEnded;
  final LiveGiftEvent? latestGiftEvent;

  const LiveStreamState({
    required this.comments,
    this.likesCount = 0,
    this.commentsCount = 0,
    this.viewerCount = 0,
    this.isLiked = false,
    this.isFollowing = false,
    this.isWsConnected = false,
    this.isRoomEnded = false,
    this.latestGiftEvent,
  });

  String get formattedLikes {
    if (likesCount >= 1000) {
      return '${(likesCount / 1000).toStringAsFixed(1)}K';
    }
    return likesCount.toString();
  }

  String get formattedComments => commentsCount.toString();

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
    bool? isRoomEnded,
    LiveGiftEvent? latestGiftEvent,
  }) {
    return LiveStreamState(
      comments: comments ?? this.comments,
      likesCount: likesCount ?? this.likesCount,
      commentsCount: commentsCount ?? this.commentsCount,
      viewerCount: viewerCount ?? this.viewerCount,
      isLiked: isLiked ?? this.isLiked,
      isFollowing: isFollowing ?? this.isFollowing,
      isWsConnected: isWsConnected ?? this.isWsConnected,
      isRoomEnded: isRoomEnded ?? this.isRoomEnded,
      latestGiftEvent: latestGiftEvent ?? this.latestGiftEvent,
    );
  }
}

class LiveStreamController extends StateNotifier<LiveStreamState> {
  final Ref? _ref;
  final String? streamId;
  TivooWebSocketClient? _wsClient;
  bool _isCommentsPaused = false;
  bool get isCommentsPaused => _isCommentsPaused;

  LiveStreamController([this._ref, this.streamId])
      : super(const LiveStreamState(comments: [])) {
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

  void _appendCommentIfNew(LiveComment comment) {
    if (_isCommentsPaused) return;
    if (comment.id.isNotEmpty && state.comments.any((c) => c.id == comment.id)) {
      return;
    }
    state = state.copyWith(
      comments: [...state.comments, comment],
      commentsCount: state.commentsCount + 1,
    );
  }

  Future<void> _initLiveChat() async {
    final roomId = streamId!;
    final token = await _getToken();

    // 1. Fetch room status, real viewer count, and real likes count
    try {
      final roomUrl = Uri.parse('${ApiConfig.baseUrl}/api/live/rooms/$roomId');
      final roomRes = await TivooHttpClient.instance.get(roomUrl).timeout(const Duration(seconds: 10));
      if (roomRes.statusCode == 200) {
        final roomData = jsonDecode(roomRes.body);
        if (roomData is Map<String, dynamic> && mounted) {
          state = state.copyWith(
            viewerCount: (roomData['viewerCount'] as num?)?.toInt() ?? state.viewerCount,
            likesCount: (roomData['likesCount'] as num?)?.toInt() ?? state.likesCount,
            isRoomEnded: roomData['status']?.toString() == 'ended',
          );
        }
      }
    } catch (_) {}

    // 2. Fetch real historical messages from MySQL
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/chat/live/$roomId/messages?limit=50');
      final res = await TivooHttpClient.instance.get(url).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && data['messages'] is List) {
          final history = (data['messages'] as List)
              .whereType<Map<String, dynamic>>()
              .map((m) => LiveComment.fromJson(m, baseUrl: ApiConfig.baseUrl))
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

    if (!mounted) return;

    // 3. Connect real WebSocket channel /ws/live/{room_id}
    _wsClient = TivooWebSocketClient(
      path: '/ws/live/$roomId',
      token: token,
      onEvent: (event, data) {
        if (!mounted) return;
        handleSocketEvent(event, data);
      },
      onConnectionChanged: (connected) {
        if (mounted) {
          state = state.copyWith(isWsConnected: connected);
        }
      },
    );
  }

  /// Processes server-emitted WebSocket events on `/ws/live/{room_id}`.
  void handleSocketEvent(String event, dynamic data) {
    if (!mounted) return;

    switch (event) {
      case 'live_chat':
      case 'live_barrage':
        if (data is Map<String, dynamic>) {
          final comment = LiveComment.fromJson(data, baseUrl: ApiConfig.baseUrl);
          _appendCommentIfNew(comment);
        }
        break;

      case 'live_like':
        if (data is Map<String, dynamic>) {
          final serverLikes = (data['likesCount'] as num?)?.toInt();
          if (serverLikes != null) {
            state = state.copyWith(likesCount: serverLikes);
          }
        }
        break;

      case 'viewer_count_updated':
        if (data is Map<String, dynamic>) {
          final count = (data['viewerCount'] as num?)?.toInt();
          if (count != null) {
            state = state.copyWith(viewerCount: count);
          }
        }
        break;

      case 'gift_sent':
        if (data is Map<String, dynamic>) {
          final gift = GiftCatalog.fromServerJson({
            'id': data['giftId']?.toString() ?? '',
            'code': data['giftCode']?.toString() ?? '',
            'name': data['giftName']?.toString() ?? 'Gift',
            'icon': data['icon']?.toString() ?? '🎁',
            'animationUrl': data['animationUrl']?.toString() ?? '',
            'coinCost': data['totalCoins'] ?? 0,
          });
          final txId = data['transactionId']?.toString() ??
              '${DateTime.now().millisecondsSinceEpoch}';
          final senderId = data['senderId']?.toString() ?? '';
          final senderUsername = (data['senderUsername']?.toString() ?? '').trim();
          final senderName = (data['senderName']?.toString() ?? '').trim();
          final displaySender = senderUsername.isNotEmpty
              ? senderUsername
              : (senderName.isNotEmpty ? senderName : 'Tivoo user');
          final quantity = (data['quantity'] as num?)?.toInt() ?? 1;
          final totalCoins = (data['totalCoins'] as num?)?.toInt() ?? 0;

          final giftEvent = LiveGiftEvent(
            transactionId: txId,
            gift: gift,
            senderId: senderId,
            senderName: displaySender,
            quantity: quantity,
            totalCoins: totalCoins,
          );

          final giftText = quantity > 1
              ? 'sent a ${gift.name} ${gift.icon} x$quantity'
              : 'sent a ${gift.name} ${gift.icon}';
          final giftComment = LiveComment(
            id: 'gift_$txId',
            senderId: senderId.isNotEmpty ? senderId : null,
            userName: displaySender,
            message: giftText,
            timestamp: DateTime.now(),
            type: LiveCommentType.gift,
          );

          final alreadyExists = state.comments.any((c) => c.id == giftComment.id);
          state = state.copyWith(
            comments: (!_isCommentsPaused && !alreadyExists)
                ? [...state.comments, giftComment]
                : state.comments,
            commentsCount: (!_isCommentsPaused && !alreadyExists)
                ? state.commentsCount + 1
                : state.commentsCount,
            latestGiftEvent: giftEvent,
          );
        }
        break;

      case 'room_started':
        state = state.copyWith(isRoomEnded: false);
        break;

      case 'room_ended':
        state = state.copyWith(isRoomEnded: true, viewerCount: 0);
        break;
    }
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

  /// Sends a live stream comment using the backend WebSocket/REST format.
  /// Displays the message only when echoed/returned by the server (`live_chat`).
  Future<void> addUserComment(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    // 1. Try WebSocket `{ "type": "chat", "content": ..., "colorHex": "#FFFFFF" }`
    final sentViaWs = _wsClient?.send({
      'type': 'chat',
      'content': trimmed,
      'colorHex': '#FFFFFF',
    }) ?? false;

    // 2. If WS is not connected, persist via REST; server also broadcasts `live_chat`
    if (!sentViaWs && streamId != null && streamId!.isNotEmpty) {
      try {
        final token = await _getToken();
        if (token == null || token.isEmpty) return;
        final url = Uri.parse('${ApiConfig.baseUrl}/api/chat/live/$streamId/messages');
        final res = await TivooHttpClient.instance.post(
          url,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'messageType': 'chat',
            'content': trimmed,
            'colorHex': '#FFFFFF',
          }),
        ).timeout(const Duration(seconds: 10));
        if ((res.statusCode == 200 || res.statusCode == 201) && mounted) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map<String, dynamic>) {
            _appendCommentIfNew(
              LiveComment.fromJson(decoded, baseUrl: ApiConfig.baseUrl),
            );
          }
        }
      } catch (_) {}
    }
  }

  void toggleLike() {
    state = state.copyWith(isLiked: !state.isLiked);
    _dispatchLike();
  }

  void incrementLikesQuickTap() {
    state = state.copyWith(isLiked: true);
    _dispatchLike();
  }

  void _dispatchLike() {
    if (streamId == null || streamId!.isEmpty) return;
    () async {
      try {
        final token = await _getToken();
        if (token == null || token.isEmpty) return;
        final url = Uri.parse('${ApiConfig.baseUrl}/api/live/rooms/$streamId/like');
        final res = await TivooHttpClient.instance.post(
          url,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ).timeout(const Duration(seconds: 10));
        if (res.statusCode == 200 && mounted) {
          final data = jsonDecode(res.body);
          if (data is Map<String, dynamic>) {
            final serverLikes = (data['likesCount'] as num?)?.toInt();
            if (serverLikes != null) {
              state = state.copyWith(likesCount: serverLikes);
            }
          }
        }
      } catch (_) {}
    }();
  }

  void toggleFollow() {
    state = state.copyWith(isFollowing: !state.isFollowing);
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
