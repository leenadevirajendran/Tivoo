import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../../core/services/tivoo_websocket_service.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../../broadcast/domain/models/live_filter.dart';
import '../../../gift/gift_options.dart';
import '../../../pk_battle/data/pk_api.dart';
import '../../../pk_battle/domain/pk_battle_models.dart';
import '../../data/live_api.dart';
import '../../domain/models/live_comment.dart';
import '../../domain/models/live_room_models.dart';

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

  /// Host switch: false when the host turned commenting off.
  final bool allowChat;

  /// Filter the host has on; every viewer draws the same one.
  final LiveFilter activeFilter;

  /// Comment the host pinned to the top, or null.
  final LiveComment? pinned;

  /// False while the host's video connection has dropped (viewers see "reconnecting").
  final bool hostConnected;

  /// True when the host removed the signed-in user from this live.
  final bool removedFromLive;

  /// A short message to show once (e.g. "The host has turned off comments"), with a counter so
  /// the same text shows again if it happens again.
  final String? notice;
  final int noticeId;

  /// The PK battle this live is in (active, or ended and showing the result), else null.
  final PkBattle? pkBattle;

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
    this.allowChat = true,
    this.activeFilter = LiveFilter.none,
    this.pinned,
    this.hostConnected = true,
    this.removedFromLive = false,
    this.notice,
    this.noticeId = 0,
    this.pkBattle,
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
    bool? allowChat,
    LiveFilter? activeFilter,
    LiveComment? pinned,
    bool clearPinned = false,
    bool? hostConnected,
    bool? removedFromLive,
    String? notice,
    int? noticeId,
    PkBattle? pkBattle,
    bool clearPkBattle = false,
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
      allowChat: allowChat ?? this.allowChat,
      activeFilter: activeFilter ?? this.activeFilter,
      pinned: clearPinned ? null : (pinned ?? this.pinned),
      hostConnected: hostConnected ?? this.hostConnected,
      removedFromLive: removedFromLive ?? this.removedFromLive,
      notice: notice ?? this.notice,
      noticeId: noticeId ?? this.noticeId,
      pkBattle: clearPkBattle ? null : (pkBattle ?? this.pkBattle),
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
            allowChat: roomData['allowChat'] != false,
            activeFilter: LiveFilter.fromId(roomData['activeFilter']?.toString()),
          );
          final pinned = roomData['pinnedMessage'];
          if (pinned is Map<String, dynamic>) {
            state = state.copyWith(pinned: LiveComment.fromJson(pinned, baseUrl: ApiConfig.baseUrl));
          }
          // Opened in the middle of a PK battle: show it straight away.
          final pkBattleId = roomData['pkBattleId']?.toString() ?? '';
          if (pkBattleId.isNotEmpty) unawaited(refreshPkBattle(pkBattleId));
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
            gifterLevel: (data['senderVipLevel'] as num?)?.toInt() ?? 0,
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

      case 'room_settings_updated':
        if (data is Map<String, dynamic>) {
          final settings = LiveRoomSettings.fromJson(data);
          final turnedOff = state.allowChat && !settings.allowChat;
          state = state.copyWith(allowChat: settings.allowChat, activeFilter: settings.activeFilter);
          if (turnedOff) _notify('The host turned off commenting');
        }
        break;

      case 'live_pinned':
        if (data is Map<String, dynamic>) {
          final pinned = LivePinnedMessage.fromJson(data).pinned;
          state = pinned == null ? state.copyWith(clearPinned: true) : state.copyWith(pinned: pinned);
        }
        break;

      case 'host_connection':
        if (data is Map<String, dynamic>) {
          state = state.copyWith(hostConnected: data['connected'] != false);
        }
        break;

      case 'viewer_removed':
        if (data is Map<String, dynamic>) {
          final removedId = data['userId']?.toString();
          final me = _ref?.read(authControllerProvider).currentUser?.id;
          if (removedId != null && removedId == me) {
            state = state.copyWith(removedFromLive: true);
          }
        }
        break;

      case 'viewer_muted':
        // Only the muted viewer is told; the server refuses their comments meanwhile.
        if (data is Map<String, dynamic>) {
          final mute = LiveMute.fromJson(data);
          final me = _ref?.read(authControllerProvider).currentUser?.id;
          if (me != null && mute.userId == me) {
            if (!mute.isMuted) {
              _notify('The host unmuted you — you can comment again');
            } else if (mute.mutedUntil == null) {
              _notify('🔇 The host muted you for the rest of this LIVE');
            } else {
              final minutes = mute.mutedUntil!.difference(DateTime.now()).inMinutes + 1;
              _notify(minutes >= 60
                  ? '🔇 The host muted you for 1 hour'
                  : '🔇 The host muted you for $minutes minute${minutes == 1 ? '' : 's'}');
            }
          }
        }
        break;

      case 'error':
        if (data is Map<String, dynamic>) {
          final message = data['message']?.toString();
          if (message != null && message.isNotEmpty) _notify(message);
        }
        break;

      case 'pk_started':
      case 'pk_score_updated':
      case 'pk_ended':
        if (data is Map<String, dynamic>) _applyPkBattle(PkBattle.fromJson(data));
        break;
    }
  }

  // ── PK battle ─────────────────────────────────────────────────────────────

  Timer? _pkResultTimer;

  /// Takes a battle update from the server, if it's about this live. Ignores late copies
  /// (a score update arriving after the result), and clears the battle when the result closes.
  void _applyPkBattle(PkBattle battle) {
    final roomId = streamId;
    if (!mounted || roomId == null || battle.sideForRoom(roomId) == null) return;
    final current = state.pkBattle;
    if (current != null && current.id == battle.id && current.isEnded && !battle.isEnded) return;
    if (!battle.isActive && !battle.isEnded) return;
    state = state.copyWith(pkBattle: battle);

    _pkResultTimer?.cancel();
    if (battle.isEnded) {
      final closesAt = battle.resultEndsAt ?? DateTime.now().add(const Duration(seconds: 15));
      var wait = closesAt.difference(DateTime.now());
      if (wait.isNegative) wait = Duration.zero;
      if (wait > const Duration(seconds: 15)) wait = const Duration(seconds: 15);
      _pkResultTimer = Timer(wait, () {
        if (mounted && state.pkBattle?.id == battle.id) state = state.copyWith(clearPkBattle: true);
      });
    }
  }

  /// Loads a battle by id (when opening a live mid-battle, or after reconnecting).
  Future<void> refreshPkBattle(String battleId) async {
    try {
      _applyPkBattle(await PkApi.battle(battleId));
    } catch (_) {}
  }

  /// Host: the result screen's "Back to solo" closes it right away.
  void closePkResult() {
    _pkResultTimer?.cancel();
    if (mounted && (state.pkBattle?.isEnded ?? false)) state = state.copyWith(clearPkBattle: true);
  }

  void _notify(String message) {
    state = state.copyWith(notice: message, noticeId: state.noticeId + 1);
  }

  // ── Host controls ─────────────────────────────────────────────────────────

  /// Host: turn commenting on or off for everyone.
  Future<bool> setCommentsEnabled(bool enabled) async {
    final roomId = streamId;
    if (roomId == null) return false;
    final previous = state.allowChat;
    state = state.copyWith(allowChat: enabled);
    try {
      final settings = await LiveApi.updateSettings(roomId, allowChat: enabled);
      if (mounted) state = state.copyWith(allowChat: settings.allowChat);
      return true;
    } on LiveApiException catch (e) {
      if (mounted) {
        state = state.copyWith(allowChat: previous);
        _notify(e.message);
      }
      return false;
    }
  }

  /// Host: pin [comment] for everyone, or unpin with null.
  Future<void> pinComment(LiveComment? comment) async {
    final roomId = streamId;
    if (roomId == null) return;
    try {
      final result = await LiveApi.pin(roomId, comment?.id);
      if (!mounted) return;
      state = result.pinned == null
          ? state.copyWith(clearPinned: true)
          : state.copyWith(pinned: result.pinned);
    } on LiveApiException catch (e) {
      if (mounted) _notify(e.message);
    }
  }

  /// Host: remove a viewer from this live. Their comments disappear from the host's list too.
  Future<bool> removeViewer(String userId) async {
    final roomId = streamId;
    if (roomId == null || userId.isEmpty) return false;
    try {
      await LiveApi.removeViewer(roomId, userId);
      if (!mounted) return true;
      state = state.copyWith(
        comments: state.comments.where((c) => c.senderId != userId).toList(),
      );
      return true;
    } on LiveApiException catch (e) {
      if (mounted) _notify(e.message);
      return false;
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
    if (!state.allowChat) {
      _notify('The host turned off commenting');
      return;
    }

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
        } else if (res.statusCode == 403 && mounted) {
          final decoded = jsonDecode(res.body);
          final detail = decoded is Map<String, dynamic> ? decoded['detail']?.toString() : null;
          _notify(detail ?? "You can't comment on this live");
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
    _pkResultTimer?.cancel();
    _wsClient?.dispose();
    super.dispose();
  }
}

final liveStreamControllerProvider = StateNotifierProvider.autoDispose
    .family<LiveStreamController, LiveStreamState, String>((ref, streamId) {
  return LiveStreamController(ref, streamId);
});
