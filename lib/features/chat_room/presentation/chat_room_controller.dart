import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/api_config.dart';
import '../../../core/network/tivoo_http_client.dart';
import '../../../core/services/session_storage.dart';
import '../../../core/services/tivoo_websocket_service.dart';
import '../../auth/presentation/controllers/auth_controller.dart';
import '../../gift/gift_options.dart';
import '../../live_stream/data/live_api.dart';
import '../../live_stream/domain/models/live_comment.dart';
import '../../live_stream/domain/models/live_room_models.dart';
import '../data/party_api.dart';
import '../data/party_audio.dart';
import '../data/party_models.dart';

/// A gift someone sent in the room (from `gift_sent`), for the animation.
class ChatRoomGift {
  final String id;
  final GiftItem gift;
  final String senderId;
  final String senderName;
  final String receiverId;
  final int quantity;

  const ChatRoomGift({
    required this.id,
    required this.gift,
    required this.senderId,
    required this.senderName,
    required this.receiverId,
    required this.quantity,
  });
}

class ChatRoomState {
  final List<PartyRoom> rooms;
  final bool roomsLoading;
  final String? roomsError;

  /// The room you're in (null on the list).
  final PartyRoom? room;
  final List<LiveComment> comments;
  final Set<String> speaking;
  final bool soundMuted;
  final bool busy;

  /// The room ended (by the host, or the server after the host vanished).
  final bool ended;

  /// End-of-room numbers; only the host may read them.
  final LiveSummary? summary;
  final DateTime? endedAt;

  /// One-off message for a toast; [noticeId] changes each time.
  final String? notice;
  final int noticeId;

  /// Latest gift for the animation; [giftId] changes each time.
  final ChatRoomGift? gift;
  final int giftId;

  /// The host just approved your seat request; changes each time.
  final int approvedId;

  /// What you gave in this room, for the summary.
  final int myGiftsSent;
  final int myCoinsSpent;

  const ChatRoomState({
    this.rooms = const [],
    this.roomsLoading = false,
    this.roomsError,
    this.room,
    this.comments = const [],
    this.speaking = const {},
    this.soundMuted = false,
    this.busy = false,
    this.ended = false,
    this.summary,
    this.endedAt,
    this.notice,
    this.noticeId = 0,
    this.gift,
    this.giftId = 0,
    this.approvedId = 0,
    this.myGiftsSent = 0,
    this.myCoinsSpent = 0,
  });

  static const _keep = Object();

  ChatRoomState copyWith({
    List<PartyRoom>? rooms,
    bool? roomsLoading,
    Object? roomsError = _keep,
    Object? room = _keep,
    List<LiveComment>? comments,
    Set<String>? speaking,
    bool? soundMuted,
    bool? busy,
    bool? ended,
    Object? summary = _keep,
    Object? endedAt = _keep,
    String? notice,
    int? noticeId,
    ChatRoomGift? gift,
    int? giftId,
    int? approvedId,
    int? myGiftsSent,
    int? myCoinsSpent,
  }) =>
      ChatRoomState(
        rooms: rooms ?? this.rooms,
        roomsLoading: roomsLoading ?? this.roomsLoading,
        roomsError: identical(roomsError, _keep) ? this.roomsError : roomsError as String?,
        room: identical(room, _keep) ? this.room : room as PartyRoom?,
        comments: comments ?? this.comments,
        speaking: speaking ?? this.speaking,
        soundMuted: soundMuted ?? this.soundMuted,
        busy: busy ?? this.busy,
        ended: ended ?? this.ended,
        summary: identical(summary, _keep) ? this.summary : summary as LiveSummary?,
        endedAt: identical(endedAt, _keep) ? this.endedAt : endedAt as DateTime?,
        notice: notice ?? this.notice,
        noticeId: noticeId ?? this.noticeId,
        gift: gift ?? this.gift,
        giftId: giftId ?? this.giftId,
        approvedId: approvedId ?? this.approvedId,
        myGiftsSent: myGiftsSent ?? this.myGiftsSent,
        myCoinsSpent: myCoinsSpent ?? this.myCoinsSpent,
      );
}

/// Chat rooms, backed by `/api/party` (seats, requests, mics), the live room socket
/// (comments, gifts, listener count, seat changes) and LiveKit audio.
class ChatRoomController extends StateNotifier<ChatRoomState> {
  ChatRoomController(this._ref) : super(const ChatRoomState()) {
    unawaited(_connectUserSocket());
    unawaited(loadRooms());
  }

  final Ref _ref;
  TivooWebSocketClient? _userSocket;
  TivooWebSocketClient? _roomSocket;
  PartyAudioSession? _audio;
  Timer? _heartbeat;
  Timer? _listReload;

  String? get myId => _ref.read(authControllerProvider).currentUser?.id;

  // ── Room list ───────────────────────────────────────────────────────────

  Future<void> loadRooms() async {
    state = state.copyWith(roomsLoading: true, roomsError: null);
    try {
      final rooms = await PartyApi.rooms();
      if (!mounted) return;
      state = state.copyWith(rooms: rooms, roomsLoading: false);
    } on LiveApiException catch (e) {
      if (!mounted) return;
      state = state.copyWith(roomsLoading: false, roomsError: e.message);
    }
  }

  Future<void> _connectUserSocket() async {
    final token = await SessionStorage.getAccessToken();
    if (!mounted || token == null || token.isEmpty) return;
    _userSocket = TivooWebSocketClient(
      path: '/ws/dm',
      token: token,
      onEvent: (event, data) {
        if (!mounted || data is! Map<String, dynamic>) return;
        switch (event) {
          case 'party_rooms_changed':
            // Several rooms may change at once: refetch once.
            _listReload?.cancel();
            _listReload = Timer(const Duration(milliseconds: 400), loadRooms);
          case 'party_seat_request':
            _onSeatRequest(data);
          case 'party_seat_request_updated':
            _onRequestUpdate(PartyRequestUpdate.fromJson(data));
        }
      },
    );
  }

  void _onSeatRequest(Map<String, dynamic> data) {
    final room = state.room;
    if (room == null || data['roomId'] != room.id || !room.isHost) return;
    final req = data['request'];
    final name = req is Map<String, dynamic> ? PartyUser.fromJson(req).displayName : 'Someone';
    _notify('🔔 $name wants to take a seat');
    unawaited(refreshRoom());
  }

  void _onRequestUpdate(PartyRequestUpdate update) {
    final room = state.room;
    if (room == null || update.roomId != room.id) return;
    if (update.userId == myId) {
      switch (update.status) {
        case 'approved':
          state = state.copyWith(approvedId: state.approvedId + 1);
        case 'rejected':
          _notify('The host declined your seat request');
        case 'removed':
          _notify('The host moved you back to listening');
      }
    }
    unawaited(refreshRoom());
  }

  // ── Entering and leaving ────────────────────────────────────────────────

  Future<bool> open(String roomId) async {
    if (state.busy) return false;
    state = state.copyWith(busy: true);
    try {
      final join = await PartyApi.join(roomId);
      if (!mounted) return false;
      await _enter(join);
      return true;
    } on LiveApiException catch (e) {
      _notify(e.message);
      unawaited(loadRooms());
      return false;
    } finally {
      if (mounted) state = state.copyWith(busy: false);
    }
  }

  Future<bool> create(String topic) async {
    if (state.busy) return false;
    state = state.copyWith(busy: true);
    try {
      final join = await PartyApi.create(topic: topic);
      if (!mounted) return false;
      await _enter(join);
      return true;
    } on LiveApiException catch (e) {
      _notify(e.message);
      return false;
    } finally {
      if (mounted) state = state.copyWith(busy: false);
    }
  }

  Future<void> _enter(PartyJoin join) async {
    await _teardown();
    final room = join.room;
    state = state.copyWith(
      room: room,
      comments: const [],
      speaking: const {},
      soundMuted: false,
      ended: false,
      summary: null,
      endedAt: null,
      myGiftsSent: 0,
      myCoinsSpent: 0,
    );
    unawaited(_loadHistory(room.id));
    final token = await SessionStorage.getAccessToken();
    if (!mounted) return;
    _roomSocket = TivooWebSocketClient(
      path: '/ws/live/${room.id}',
      token: token,
      onEvent: (event, data) {
        if (mounted) _onRoomEvent(event, data);
      },
    );
    if (room.isHost) {
      _heartbeat = Timer.periodic(const Duration(seconds: 30), (_) {
        unawaited(PartyApi.heartbeat(room.id).catchError((_) {}));
      });
    }
    if (join.rtc.canConnect) {
      final audio = PartyAudioSession(refreshToken: () async {
        final pass = await PartyApi.token(room.id);
        return (url: pass.serverUrl, token: pass.token);
      });
      _audio = audio;
      audio.speaking.addListener(() {
        if (mounted) state = state.copyWith(speaking: audio.speaking.value);
      });
      audio.problem.addListener(() {
        final p = audio.problem.value;
        if (p != null) _notify(p);
      });
      try {
        await audio.connect(url: join.rtc.serverUrl, token: join.rtc.token);
        _applyMic();
      } catch (_) {
        _notify('Could not connect the room audio. Try leaving and joining again.');
      }
    } else {
      _notify('Room audio is not available right now.');
    }
  }

  Future<void> _loadHistory(String roomId) async {
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/chat/live/$roomId/messages?limit=50');
      final res = await TivooHttpClient.instance.get(url).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200 || !mounted || state.room?.id != roomId) return;
      final data = jsonDecode(res.body);
      if (data is! Map<String, dynamic> || data['messages'] is! List) return;
      final history = (data['messages'] as List)
          .whereType<Map<String, dynamic>>()
          .map((m) => LiveComment.fromJson(m, baseUrl: ApiConfig.baseUrl))
          .toList();
      final seen = {for (final c in history) c.id};
      state = state.copyWith(comments: [...history, ...state.comments.where((c) => !seen.contains(c.id))]);
    } catch (_) {}
  }

  void _onRoomEvent(String event, dynamic data) {
    final room = state.room;
    if (room == null || data is! Map<String, dynamic>) return;
    switch (event) {
      case 'live_chat':
      case 'live_barrage':
        _addComment(LiveComment.fromJson(data, baseUrl: ApiConfig.baseUrl));
      case 'gift_sent':
        _onGift(data);
      case 'viewer_count_updated':
        final count = (data['viewerCount'] as num?)?.toInt();
        if (count != null) state = state.copyWith(room: room.withListeners(count));
      case 'party_seats_updated':
        state = state.copyWith(room: room.withSeats(PartyRoom.seatsFromEvent(data['seats']), myId: myId));
        _applyMic();
      case 'room_ended':
        unawaited(_onEnded());
      case 'viewer_removed':
        if (data['userId'] == myId) {
          _notify('The host removed you from this room');
          unawaited(_teardown());
          state = state.copyWith(room: null);
          unawaited(loadRooms());
        }
    }
  }

  void _addComment(LiveComment comment) {
    if (comment.id.isNotEmpty && state.comments.any((c) => c.id == comment.id)) return;
    final next = [...state.comments, comment];
    state = state.copyWith(comments: next.length > 100 ? next.sublist(next.length - 100) : next);
  }

  void _onGift(Map<String, dynamic> data) {
    final gift = GiftCatalog.fromServerJson({
      'id': data['giftId']?.toString() ?? '',
      'code': data['giftCode']?.toString() ?? '',
      'name': data['giftName']?.toString() ?? 'Gift',
      'icon': data['icon']?.toString() ?? '🎁',
      'animationUrl': data['animationUrl']?.toString() ?? '',
      'coinCost': data['totalCoins'] ?? 0,
    });
    final txId = data['transactionId']?.toString() ?? '${DateTime.now().microsecondsSinceEpoch}';
    final username = (data['senderUsername']?.toString() ?? '').trim();
    final name = (data['senderName']?.toString() ?? '').trim();
    final sender = username.isNotEmpty ? username : (name.isNotEmpty ? name : 'Tivoo user');
    final receiverId = data['receiverId']?.toString() ?? '';
    final quantity = (data['quantity'] as num?)?.toInt() ?? 1;
    final receiver = state.room?.seatOf(receiverId)?.user.displayName;
    _addComment(LiveComment(
      id: 'gift_$txId',
      senderId: data['senderId']?.toString(),
      userName: sender,
      message: 'sent ${gift.name} ${gift.icon}${quantity > 1 ? ' x$quantity' : ''}'
          '${receiver != null ? ' to $receiver' : ''}',
      timestamp: DateTime.now(),
      type: LiveCommentType.gift,
    ));
    state = state.copyWith(
      gift: ChatRoomGift(
        id: txId,
        gift: gift,
        senderId: data['senderId']?.toString() ?? '',
        senderName: sender,
        receiverId: receiverId,
        quantity: quantity,
      ),
      giftId: state.giftId + 1,
    );
  }

  Future<void> _onEnded() async {
    final room = state.room;
    if (room == null || state.ended) return;
    await _teardown();
    LiveSummary? summary;
    if (room.isHost) {
      try {
        summary = await LiveApi.summary(room.id);
      } catch (_) {}
    }
    if (!mounted) return;
    state = state.copyWith(
      room: room.ended(),
      ended: true,
      summary: summary,
      endedAt: summary?.endedAt ?? DateTime.now(),
    );
    unawaited(loadRooms());
  }

  /// Listener or speaker leaving; the room carries on.
  Future<void> leaveRoom() async {
    final room = state.room;
    await _teardown();
    if (room != null) unawaited(PartyApi.leave(room.id).catchError((_) {}));
    if (!mounted) return;
    state = state.copyWith(room: null, ended: false);
    unawaited(loadRooms());
  }

  /// Host ending the room for everyone.
  Future<void> endRoom() async {
    final room = state.room;
    if (room == null) return;
    try {
      await PartyApi.end(room.id);
    } on LiveApiException catch (e) {
      _notify(e.message);
    }
    await _onEnded();
  }

  /// From the "Room ended" screen back to the list.
  void backToList() {
    state = state.copyWith(room: null, ended: false, summary: null, endedAt: null);
    unawaited(loadRooms());
  }

  Future<void> _teardown() async {
    _heartbeat?.cancel();
    _heartbeat = null;
    _roomSocket?.dispose();
    _roomSocket = null;
    final audio = _audio;
    _audio = null;
    await audio?.dispose();
  }

  // ── Seats and mic ───────────────────────────────────────────────────────

  Future<void> refreshRoom() async {
    final room = state.room;
    if (room == null || state.ended) return;
    try {
      final next = await PartyApi.room(room.id);
      if (!mounted || state.room?.id != room.id) return;
      if (next.isEnded) {
        await _onEnded();
        return;
      }
      state = state.copyWith(room: next);
      _applyMic();
    } catch (_) {}
  }

  /// Your voice goes out only while you're on a seat with your mic on.
  void _applyMic() {
    final room = state.room;
    final seat = room?.seatOf(myId ?? '');
    unawaited(_audio?.setMicWanted(seat != null && seat.micOn));
  }

  Future<void> _act(Future<PartyRoom> Function(String roomId) call, {String? done}) async {
    final room = state.room;
    if (room == null) return;
    try {
      final next = await call(room.id);
      if (!mounted || state.room?.id != room.id) return;
      state = state.copyWith(room: next);
      _applyMic();
      if (done != null) _notify(done);
    } on LiveApiException catch (e) {
      _notify(e.message);
      unawaited(refreshRoom());
    }
  }

  Future<void> requestSeat({int? seatIndex}) =>
      _act((id) => PartyApi.requestSeat(id, seatIndex: seatIndex), done: '📨 Request sent to the host');

  Future<void> cancelRequest() => _act(PartyApi.cancelRequest, done: 'Seat request cancelled');

  Future<void> approve(String userId) => _act((id) => PartyApi.approve(id, userId));

  Future<void> reject(String userId) => _act((id) => PartyApi.reject(id, userId));

  Future<void> leaveSeat() => _act(PartyApi.leaveSeat, done: 'You left your seat and are listening');

  Future<void> removeFromSeat(int seatIndex) => _act((id) => PartyApi.removeFromSeat(id, seatIndex));

  /// Your own mic on/off. Listeners are told to take a seat first.
  Future<void> toggleMic() async {
    final room = state.room;
    final seat = room?.seatOf(myId ?? '');
    if (room == null) return;
    if (seat == null) {
      _notify(room.isRequestPending
          ? 'Waiting for the host to give you a seat'
          : 'Take a seat to speak: tap Join');
      return;
    }
    await _act((id) => PartyApi.setMic(id, seat.index, !seat.micOn),
        done: seat.micOn ? 'Mic muted 🔇' : 'Mic on 🎙️');
  }

  /// Host muting someone (only they can unmute themselves).
  Future<void> muteSeat(int seatIndex) => _act((id) => PartyApi.setMic(id, seatIndex, false));

  Future<void> toggleSound() async {
    final muted = !state.soundMuted;
    state = state.copyWith(soundMuted: muted);
    await _audio?.setSoundMuted(muted);
    _notify(muted ? 'Room sound off 🔇' : 'Room sound on 🔊');
  }

  /// Host taking someone out of the room (they can't come back to it).
  Future<void> removePerson(String userId) async {
    final room = state.room;
    if (room == null) return;
    try {
      await LiveApi.removeViewer(room.id, userId);
      unawaited(refreshRoom());
    } on LiveApiException catch (e) {
      _notify(e.message);
    }
  }

  Future<List<LiveViewer>> listeners() async {
    final room = state.room;
    if (room == null) return const [];
    return (await LiveApi.viewers(room.id)).viewers;
  }

  // ── Comments and gifts ──────────────────────────────────────────────────

  Future<void> sendComment(String text) async {
    final trimmed = text.trim();
    final room = state.room;
    if (trimmed.isEmpty || room == null) return;
    final viaSocket = _roomSocket?.send({'type': 'chat', 'content': trimmed, 'colorHex': '#FFFFFF'}) ?? false;
    if (viaSocket) return;
    try {
      final token = await SessionStorage.getAccessToken();
      final res = await TivooHttpClient.instance
          .post(
            Uri.parse('${ApiConfig.baseUrl}/api/chat/live/${room.id}/messages'),
            headers: {
              'Content-Type': 'application/json',
              if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'messageType': 'chat', 'content': trimmed, 'colorHex': '#FFFFFF'}),
          )
          .timeout(const Duration(seconds: 10));
      final body = jsonDecode(res.body);
      if ((res.statusCode == 200 || res.statusCode == 201) && body is Map<String, dynamic>) {
        _addComment(LiveComment.fromJson(body, baseUrl: ApiConfig.baseUrl));
      } else if (body is Map<String, dynamic> && body['detail'] is String) {
        _notify(body['detail'] as String);
      }
    } catch (_) {
      _notify('Could not send your comment');
    }
  }

  /// Gifts you sent (the server already charged them), for the end-of-room summary.
  void recordMyGift({required int quantity, required int coins}) {
    state = state.copyWith(
      myGiftsSent: state.myGiftsSent + quantity,
      myCoinsSpent: state.myCoinsSpent + coins,
    );
  }

  void _notify(String message) {
    if (!mounted) return;
    state = state.copyWith(notice: message, noticeId: state.noticeId + 1);
  }

  @override
  void dispose() {
    final room = state.room;
    // Closing the screen: a host ends the room, anyone else leaves it.
    if (room != null && !state.ended) {
      final call = room.isHost ? PartyApi.end(room.id).then((_) {}) : PartyApi.leave(room.id);
      unawaited(call.catchError((_) {}));
    }
    _listReload?.cancel();
    _userSocket?.dispose();
    unawaited(_teardown());
    super.dispose();
  }
}

final chatRoomControllerProvider =
    StateNotifierProvider.autoDispose<ChatRoomController, ChatRoomState>((ref) => ChatRoomController(ref));
