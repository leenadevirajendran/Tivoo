import 'dart:async';
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../../core/services/tivoo_websocket_service.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/models/chat_message.dart';
import '../../domain/models/message_privacy_settings.dart';
import '../../../../core/utils/server_time.dart';

/// A banner about new messages. Never carries the message text, like Instagram.
class IncomingMessageAlert {
  const IncomingMessageAlert({
    required this.peerId,
    required this.name,
    required this.avatar,
    required this.count,
    required this.senders,
  });

  /// The one person who wrote (when [senders] is 1).
  final String peerId;
  final String name;
  final String avatar;

  /// New messages since the last banner went away.
  final int count;

  /// How many different people wrote.
  final int senders;

  String get title => senders > 1 ? '$count new messages' : name;
  String get message => senders > 1
      ? 'From $senders people'
      : (count == 1 ? 'sent you a message' : '$count new messages');
}

/// State of the Messages feature.
class MessagesState {
  final List<ChatConversation> conversations;
  final Map<String, List<ChatMessage>> threadMessages;
  final MessagePrivacySettings privacySettings;
  final String searchQuery;
  final bool isLoading;

  /// Latest banner, and a counter that changes every time a new one should show.
  final IncomingMessageAlert? incoming;
  final int incomingId;

  const MessagesState({
    this.conversations = const [],
    this.threadMessages = const {},
    this.privacySettings = const MessagePrivacySettings(
      mode: MessagePrivacyMode.everyone,
    ),
    this.searchQuery = '',
    this.isLoading = false,
    this.incoming,
    this.incomingId = 0,
  });

  /// Chats with something unread: the number on the Messages button.
  int get unreadChats => conversations.where((c) => c.unreadCount > 0).length;

  int get totalUnreadCount =>
      conversations.fold<int>(0, (sum, conv) => sum + conv.unreadCount);

  List<ChatConversation> get filteredConversations {
    if (searchQuery.trim().isEmpty) return conversations;
    final query = searchQuery.trim().toLowerCase();
    return conversations.where((c) {
      return c.peerName.toLowerCase().contains(query) ||
          c.peerUsername.toLowerCase().contains(query) ||
          c.lastMessage.toLowerCase().contains(query);
    }).toList();
  }

  MessagesState copyWith({
    List<ChatConversation>? conversations,
    Map<String, List<ChatMessage>>? threadMessages,
    MessagePrivacySettings? privacySettings,
    String? searchQuery,
    bool? isLoading,
    IncomingMessageAlert? incoming,
    int? incomingId,
  }) {
    return MessagesState(
      incoming: incoming ?? this.incoming,
      incomingId: incomingId ?? this.incomingId,
      conversations: conversations ?? this.conversations,
      threadMessages: threadMessages ?? this.threadMessages,
      privacySettings: privacySettings ?? this.privacySettings,
      searchQuery: searchQuery ?? this.searchQuery,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

/// Controller managing direct messaging, conversations, and privacy settings connected to live backend APIs.
class MessagesController extends StateNotifier<MessagesState> {
  final Ref? _ref;
  final http.Client _http;
  TivooWebSocketClient? _dmWsClient;

  /// The chat on screen right now. Only that chat is reloaded when a message arrives,
  /// because loading a chat tells the server its messages were seen.
  String? _openPeerId;

  MessagesController([this._ref, http.Client? httpClient])
      : _http = httpClient ?? TivooHttpClient.instance,
        super(const MessagesState()) {
    if (_ref != null) {
      fetchConversations();
      _initDmWebSocket();
      _lifecycle = _AppLifecycleWatcher(_onLifecycle);
      WidgetsBinding.instance.addObserver(_lifecycle!);
    }
  }

  _AppLifecycleWatcher? _lifecycle;
  bool _inForeground = true;

  /// Called every minute by the Messages and chat screens while they are open, so
  /// "Active now" / "Active 5m ago" stay current.
  void refreshActivity() {
    if (_inForeground) fetchConversations();
  }

  /// The live connection is what tells the server the app is open ("Active now"), so it is
  /// closed when the app goes to the background and opened again when the person comes back.
  void _onLifecycle(AppLifecycleState s) {
    if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden || s == AppLifecycleState.detached) {
      if (!_inForeground) return;
      _inForeground = false;
      _dmWsClient?.dispose();
      _dmWsClient = null;
    } else if (s == AppLifecycleState.resumed) {
      if (_inForeground && _dmWsClient != null) return;
      _inForeground = true;
      if (_dmWsClient == null) _initDmWebSocket();
      fetchConversations();
      final open = _openPeerId;
      if (open != null) fetchThreadMessages(open); // messages that came while away
    }
  }

  Future<void> _initDmWebSocket() async {
    String? token = _ref?.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) {
      token = await SessionStorage.getAccessToken();
    }
    if (token == null || token.isEmpty) return;
    // Went to the background while the token loaded, or already connected.
    if (!_inForeground || _dmWsClient != null) return;

    _dmWsClient = TivooWebSocketClient(
      path: '/ws/dm',
      token: token,
      onEvent: (event, data) {
        // The server's event is `dm_message` (see backend/docs/events.md). It is also sent to the
        // sender, so the other person is whichever side isn't me.
        if (event == 'dm_message' && data is Map<String, dynamic>) {
          final myId = _ref?.read(authControllerProvider).currentUser?.id ?? '';
          final senderId = data['senderId']?.toString() ?? '';
          final peerId = senderId == myId ? data['recipientId']?.toString() ?? '' : senderId;
          if (peerId.isNotEmpty) {
            if (peerId == _openPeerId) fetchThreadMessages(peerId);
            if (senderId != myId) receiveIncoming(data);
            fetchConversations();
          }
        } else if (event == 'dm_read' && data is Map<String, dynamic>) {
          applyRead(data['readerId']?.toString() ?? '');
        } else if (event == 'dm_unsent' && data is Map<String, dynamic>) {
          // A message was unsent (by me on another phone, or by the other person).
          removeMessageLocally(data['messageId']?.toString() ?? '');
          fetchConversations();
        }
      },
    );
  }

  /// The chat screen with [peerId] opened (or closed, with null).
  void setOpenChat(String? peerId) {
    _openPeerId = peerId;
    if (peerId != null) {
      _recent.remove(peerId);
      // Opening the chat reads it: clear its unread count straight away.
      state = state.copyWith(conversations: [
        for (final c in state.conversations) c.peerId == peerId ? c.copyWith(unreadCount: 0) : c,
      ]);
    }
  }

  /// New messages per person since the last banner was dismissed (for "3 new messages").
  final Map<String, int> _recent = {};
  DateTime _recentSince = DateTime.fromMillisecondsSinceEpoch(0);

  /// Someone else's message arrived: raise the chat's unread count and show a banner,
  /// unless that chat is already open.
  void receiveIncoming(Map<String, dynamic> data) {
    final senderId = data['senderId']?.toString() ?? '';
    if (senderId.isEmpty || senderId == _openPeerId) return;
    final now = DateTime.now();
    // Messages within a few seconds of each other share one banner.
    if (now.difference(_recentSince) > const Duration(seconds: 8)) _recent.clear();
    _recentSince = now;
    _recent[senderId] = (_recent[senderId] ?? 0) + 1;

    final known = state.conversations.any((c) => c.peerId == senderId);
    final name = (data['senderUsername']?.toString().isNotEmpty ?? false)
        ? data['senderUsername'].toString()
        : (data['senderName']?.toString() ?? 'Someone');
    var avatar = data['senderAvatar']?.toString() ?? '';
    if (avatar.startsWith('/')) avatar = '${ApiConfig.baseUrl}$avatar';
    state = state.copyWith(
      conversations: known
          ? [
              for (final c in state.conversations)
                c.peerId == senderId ? c.copyWith(unreadCount: c.unreadCount + 1) : c,
            ]
          : null,
      incoming: IncomingMessageAlert(
        peerId: senderId,
        name: name,
        avatar: avatar,
        count: _recent.values.fold(0, (a, b) => a + b),
        senders: _recent.length,
      ),
      incomingId: state.incomingId + 1,
    );
  }

  /// The other person read the chat: my messages to them now show "Seen".
  void applyRead(String readerId) {
    final thread = state.threadMessages[readerId];
    if (readerId.isEmpty || thread == null) return;
    var changed = false;
    final updated = [
      for (final m in thread)
        if (m.isMe && (m.status == MessageStatus.delivered || m.status == MessageStatus.sent))
          (() {
            changed = true;
            return m.copyWith(status: MessageStatus.read);
          })()
        else
          m,
    ];
    if (!changed) return;
    state = state.copyWith(threadMessages: {...state.threadMessages, readerId: updated});
  }

  @override
  void dispose() {
    if (_lifecycle != null) WidgetsBinding.instance.removeObserver(_lifecycle!);
    _dmWsClient?.dispose();
    super.dispose();
  }

  /// Fetches real direct message inbox threads from GET /api/dm/conversations.
  Future<void> fetchConversations() async {
    String? token = _ref?.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) {
      token = await SessionStorage.getAccessToken();
    }
    if (token == null || token.isEmpty) return;

    state = state.copyWith(isLoading: true);
    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/dm/conversations');
      final res = await _http.get(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && data['conversations'] is List) {
          final list = (data['conversations'] as List).map((c) {
            String avatar = c['peerAvatar']?.toString() ?? '';
            if (avatar.startsWith('/')) {
              avatar = '${ApiConfig.baseUrl}$avatar';
            }
            return ChatConversation(
              id: c['id']?.toString() ?? '',
              peerId: c['peerId']?.toString() ?? '',
              peerName: c['peerName']?.toString() ?? 'User',
              peerUsername: c['peerUsername']?.toString() ?? '',
              peerAvatar: avatar,
              isVerified: c['peerVerified'] == true,
              isOnline: c['peerOnline'] == true,
              lastActiveAt: parseServerTime(c['peerLastActiveAt']),
              lastMessage: c['lastMessage']?.toString() ?? '',
              lastMessageTime: parseServerTime(c['lastMessageTime']) ?? DateTime.now(),
              unreadCount: (c['unreadCount'] as num?)?.toInt() ?? 0,
            );
          }).toList();

          state = state.copyWith(conversations: list, isLoading: false);
          return;
        }
      }
    } catch (_) {}
    state = state.copyWith(isLoading: false);
  }

  /// Fetches message thread with [peerId] from GET /api/dm/with/{peer_id}/messages.
  Future<void> fetchThreadMessages(String peerId) async {
    final authState = _ref?.read(authControllerProvider);
    String? token = authState?.accessToken;
    if (token == null || token.isEmpty) {
      token = await SessionStorage.getAccessToken();
    }
    final myUserId = authState?.currentUser?.id ?? '';
    if (token == null || token.isEmpty || peerId.isEmpty) return;

    try {
      final url = Uri.parse('${ApiConfig.baseUrl}/api/dm/with/$peerId/messages?page=1&page_size=50');
      final res = await _http.get(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 15));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data is Map<String, dynamic> && data['messages'] is List) {
          final messages = (data['messages'] as List)
              .whereType<Map<String, dynamic>>()
              .map((m) => _parseMessage(m, myUserId: myUserId, peerId: peerId))
              .toList();

          // Messages still sending (or that failed) stay at the end until they go through.
          final pending = (state.threadMessages[peerId] ?? const <ChatMessage>[])
              .where((m) => m.status == MessageStatus.sending || m.status == MessageStatus.failed)
              .where((m) => !messages.any((s) => s.id == m.id));
          final currentMap = Map<String, List<ChatMessage>>.from(state.threadMessages);
          currentMap[peerId] = [...messages, ...pending];
          state = state.copyWith(threadMessages: currentMap);
        }
      }
    } catch (_) {}
  }

  static ChatMessage _parseMessage(
    Map<String, dynamic> m, {
    required String myUserId,
    required String peerId,
  }) {
    final senderId = m['senderId']?.toString() ?? '';
    final isMe = senderId == myUserId;
    final type = switch (m['messageType']?.toString()) {
      'heart' => MessageType.heart,
      'image' => MessageType.image,
      'reel' => MessageType.reel,
      'room_invite' => MessageType.roomInvite,
      _ => MessageType.text,
    };

    String avatar = m['senderAvatar']?.toString() ?? '';
    if (avatar.startsWith('/')) avatar = '${ApiConfig.baseUrl}$avatar';

    return ChatMessage(
      id: m['id']?.toString() ?? '',
      conversationId: m['conversationId']?.toString() ?? peerId,
      senderId: senderId,
      senderName: m['senderName']?.toString() ?? (isMe ? 'You' : 'User'),
      senderAvatar: avatar,
      // A photo without a caption is stored as "📷 Photo" for the chat list; the bubble shows only the photo.
      text: type == MessageType.image && m['content']?.toString() == '📷 Photo' ? '' : m['content']?.toString() ?? '',
      timestamp: parseServerTime(m['createdAt']) ?? DateTime.now(),
      isMe: isMe,
      status: m['isRead'] == true ? MessageStatus.read : MessageStatus.delivered,
      type: type,
      mediaPath: type == MessageType.reel || type == MessageType.roomInvite ? null : m['mediaUrl']?.toString(),
      reel: type == MessageType.reel ? SharedReel.fromJson(m['reel'], baseUrl: ApiConfig.baseUrl) : null,
      roomInvite: type == MessageType.roomInvite
          ? RoomInvite.fromJson(m['roomInvite'], baseUrl: ApiConfig.baseUrl)
          : null,
    );
  }

  /// Sends a reel to [peerId] as a direct message. Returns null on success, or a message to show.
  Future<String?> sendReel({required String peerId, required String videoId}) =>
      _sendSpecial(peerId, {'messageType': 'reel', 'videoId': videoId});

  /// Invites [peerId] to the chat room [roomId]: they get a card with a Join button,
  /// and a notification that opens the room. Returns null on success, or a message to show.
  Future<String?> sendRoomInvite({required String peerId, required String roomId}) =>
      _sendSpecial(peerId, {'messageType': 'room_invite', 'roomId': roomId});

  Future<String?> _sendSpecial(String peerId, Map<String, dynamic> payload) async {
    String? token = _ref?.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) token = await SessionStorage.getAccessToken();
    if (token == null || token.isEmpty) return 'Please log in first.';

    try {
      final res = await _http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/dm/with/${Uri.encodeComponent(peerId)}/messages'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 15));

      final body = res.body.isEmpty ? null : jsonDecode(res.body);
      if (res.statusCode != 201 || body is! Map<String, dynamic>) {
        final error = body is Map<String, dynamic> ? body['error'] ?? body['detail'] : null;
        return error is String && error.isNotEmpty ? error : 'Could not send. Please try again.';
      }

      final myId = _ref?.read(authControllerProvider).currentUser?.id ?? '';
      final sent = _parseMessage(body, myUserId: myId, peerId: peerId);
      state = state.copyWith(
        threadMessages: {
          ...state.threadMessages,
          peerId: [...?state.threadMessages[peerId], sent],
        },
      );
      unawaited(fetchConversations());
      return null;
    } catch (_) {
      return 'Unable to reach server. Please check your internet connection.';
    }
  }

  /// Takes a message out of whichever chat holds it (after an unsend or a delete).
  void removeMessageLocally(String messageId) {
    if (messageId.isEmpty) return;
    var changed = false;
    final updated = <String, List<ChatMessage>>{};
    state.threadMessages.forEach((peer, list) {
      final kept = list.where((m) => m.id != messageId).toList();
      if (kept.length != list.length) changed = true;
      updated[peer] = kept;
    });
    if (changed) state = state.copyWith(threadMessages: updated);
  }

  /// Unsend my own message for both people. Returns null on success, or a message to show.
  Future<String?> unsendMessage(String messageId) => _deleteMessage(messageId, 'everyone');

  /// Delete a message only for me; the other person keeps it.
  Future<String?> deleteMessageForMe(String messageId) => _deleteMessage(messageId, 'me');

  Future<String?> _deleteMessage(String messageId, String scope) async {
    if (messageId.isEmpty) return 'This message is still sending.';
    final error = await _sendDelete(
      '/api/dm/messages/${Uri.encodeComponent(messageId)}?scope=$scope',
    );
    if (error != null) return error;
    removeMessageLocally(messageId);
    unawaited(fetchConversations());
    return null;
  }

  /// Delete the whole chat with [peerId] for me only. It comes back if they message again.
  Future<String?> deleteChat(String peerId) async {
    final conv = state.conversations.where((c) => c.peerId == peerId).firstOrNull;
    if (conv == null || conv.id.isEmpty) return 'This chat is already gone.';
    final error = await _sendDelete('/api/dm/conversations/${Uri.encodeComponent(conv.id)}');
    if (error != null) return error;
    final threads = Map<String, List<ChatMessage>>.from(state.threadMessages)..remove(peerId);
    state = state.copyWith(
      conversations: state.conversations.where((c) => c.peerId != peerId).toList(),
      threadMessages: threads,
    );
    return null;
  }

  Future<String?> _sendDelete(String path) async {
    String? token = _ref?.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) token = await SessionStorage.getAccessToken();
    if (token == null || token.isEmpty) return 'Please log in first.';
    try {
      final res = await _http.delete(
        Uri.parse('${ApiConfig.baseUrl}$path'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) return null;
      final body = res.body.isEmpty ? null : jsonDecode(res.body);
      final error = body is Map<String, dynamic> ? body['error'] ?? body['detail'] : null;
      return error is String && error.isNotEmpty ? error : 'Could not delete. Please try again.';
    } catch (_) {
      return 'Unable to reach server. Please check your internet connection.';
    }
  }

  /// Sets search filter in inbox.
  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  /// Updates private messaging privacy mode (Everyone vs Followers Only).
  void setPrivacyMode(MessagePrivacyMode mode) {
    state = state.copyWith(
      privacySettings: state.privacySettings.copyWith(mode: mode),
    );
  }

  /// Checks if current user is allowed to send a message to [targetUserId].
  bool canMessageUser(String targetUserId, {required bool isFollowing}) {
    if (isFollowing) return true;
    final existingConv = state.conversations.firstWhere(
      (c) => c.peerId == targetUserId,
      orElse: () => ChatConversation(
        id: '',
        peerId: '',
        peerName: '',
        peerUsername: '',
        peerAvatar: '',
        lastMessage: '',
        lastMessageTime: DateTime.now(),
      ),
    );
    if (existingConv.requiresFollow && !isFollowing) {
      return false;
    }
    return true;
  }

  /// Retrieves or initializes a conversation with [peerId].
  ChatConversation getOrCreateConversation({
    required String peerId,
    required String peerName,
    required String peerAvatar,
    String peerUsername = '',
    bool isVerified = false,
  }) {
    final existingIndex =
        state.conversations.indexWhere((c) => c.peerId == peerId);
    if (existingIndex != -1) {
      return state.conversations[existingIndex];
    }

    final newConv = ChatConversation(
      id: 'conv_${DateTime.now().millisecondsSinceEpoch}',
      peerId: peerId,
      peerName: peerName,
      peerUsername: peerUsername.isNotEmpty
          ? peerUsername
          : '@${peerName.toLowerCase().replaceAll(' ', '')}',
      peerAvatar: peerAvatar,
      isVerified: isVerified,
      lastMessage: '',
      lastMessageTime: DateTime.now(),
      unreadCount: 0,
    );

    state = state.copyWith(
      conversations: [newConv, ...state.conversations],
      threadMessages: {
        ...state.threadMessages,
        peerId: state.threadMessages[peerId] ?? [],
      },
    );
    return newConv;
  }

  /// Marks a conversation as read.
  void markAsRead(String peerId) {
    final updatedList = state.conversations.map((c) {
      if (c.peerId == peerId && c.unreadCount > 0) {
        return c.copyWith(unreadCount: 0);
      }
      return c;
    }).toList();

    state = state.copyWith(conversations: updatedList);
  }

  /// Sends a real direct message via POST /api/dm/with/{peer_id}/messages.
  Future<void> sendMessage({
    required String peerId,
    required String text,
    MessageType type = MessageType.text,
    String? mediaPath,
  }) async {
    if (mediaPath != null) {
      return sendImage(peerId: peerId, localPath: mediaPath);
    }
    if (text.trim().isEmpty && type != MessageType.heart) {
      return;
    }

    final now = DateTime.now();
    final tempId = 'msg_${now.millisecondsSinceEpoch}';
    final userMessage = ChatMessage(
      id: tempId,
      conversationId: peerId,
      senderId: 'me',
      senderName: 'You',
      senderAvatar: '',
      text: type == MessageType.heart ? '❤️' : text.trim(),
      timestamp: now,
      isMe: true,
      status: MessageStatus.sending,
      type: type,
    );

    final currentThread = List<ChatMessage>.from(state.threadMessages[peerId] ?? []);
    currentThread.add(userMessage);

    final previewText = type == MessageType.heart ? '❤️ Heart' : text.trim();

    final updatedConversations = state.conversations.map((c) {
      if (c.peerId == peerId) {
        return c.copyWith(
          lastMessage: previewText,
          lastMessageTime: now,
        );
      }
      return c;
    }).toList();

    state = state.copyWith(
      threadMessages: {
        ...state.threadMessages,
        peerId: currentThread,
      },
      conversations: updatedConversations,
    );

    // Dispatch to real backend
    String? token = _ref?.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) {
      token = await SessionStorage.getAccessToken();
    }
    if (token != null && token.isNotEmpty) {
      try {
        final url = Uri.parse('${ApiConfig.baseUrl}/api/dm/with/$peerId/messages');
        final res = await _http.post(
          url,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'content': userMessage.text,
            'messageType': type == MessageType.heart ? 'heart' : 'text',
          }),
        ).timeout(const Duration(seconds: 15));

        if (res.statusCode == 201) {
          final data = jsonDecode(res.body);
          final serverId = data['id']?.toString() ?? tempId;
          _updateMessageStatus(peerId, tempId, MessageStatus.delivered, newId: serverId);
          return;
        }
      } catch (_) {}
    }

    _updateMessageStatus(peerId, tempId, MessageStatus.failed);
  }

  /// Sends a photo: shows it at once, uploads it (POST /api/dm/media), then sends it as
  /// an image message. If anything fails the bubble shows "Not sent · Tap to retry".
  Future<void> sendImage({required String peerId, required String localPath, String caption = ''}) async {
    final now = DateTime.now();
    final tempId = 'msg_${now.microsecondsSinceEpoch}';
    final local = ChatMessage(
      id: tempId,
      conversationId: peerId,
      senderId: 'me',
      senderName: 'You',
      senderAvatar: '',
      text: caption.trim(),
      timestamp: now,
      isMe: true,
      status: MessageStatus.sending,
      type: MessageType.image,
      mediaPath: localPath,
    );
    state = state.copyWith(
      threadMessages: {
        ...state.threadMessages,
        peerId: [...?state.threadMessages[peerId], local],
      },
      conversations: [
        for (final c in state.conversations)
          c.peerId == peerId ? c.copyWith(lastMessage: '📷 Photo', lastMessageTime: now) : c,
      ],
    );
    await _deliverImage(peerId, local);
  }

  Future<void> _deliverImage(String peerId, ChatMessage local) async {
    String? token = _ref?.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) token = await SessionStorage.getAccessToken();
    if (token == null || token.isEmpty) {
      _updateMessageStatus(peerId, local.id, MessageStatus.failed);
      return;
    }
    try {
      final path = local.mediaPath ?? '';
      // Already uploaded on an earlier try: just send it.
      var mediaUrl = path.startsWith('http') || path.startsWith('/media/') ? path : '';
      if (mediaUrl.isEmpty) {
        final request = http.MultipartRequest('POST', Uri.parse('${ApiConfig.baseUrl}/api/dm/media'))
          ..headers['Authorization'] = 'Bearer $token'
          ..files.add(await http.MultipartFile.fromPath('file', path));
        final uploaded = await http.Response.fromStream(
          await _http.send(request).timeout(const Duration(seconds: 60)),
        );
        final body = uploaded.body.isEmpty ? null : jsonDecode(uploaded.body);
        if (uploaded.statusCode != 201 || body is! Map<String, dynamic>) {
          _updateMessageStatus(peerId, local.id, MessageStatus.failed);
          return;
        }
        mediaUrl = body['mediaUrl']?.toString() ?? '';
      }
      final res = await _http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/api/dm/with/$peerId/messages'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
            body: jsonEncode({'messageType': 'image', 'mediaUrl': mediaUrl, 'content': local.text}),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode == 201) {
        final data = jsonDecode(res.body);
        _replaceMessage(peerId, local.id, (m) => m.copyWith(
              id: data is Map<String, dynamic> ? data['id']?.toString() : null,
              status: MessageStatus.delivered,
            ));
        unawaited(fetchConversations());
        return;
      }
      // Remember the uploaded photo so a retry doesn't upload it again.
      _replaceMessage(peerId, local.id, (m) => m.copyWith(mediaPath: mediaUrl, status: MessageStatus.failed));
    } catch (_) {
      _updateMessageStatus(peerId, local.id, MessageStatus.failed);
    }
  }

  /// "Tap to retry" on a message that didn't send.
  Future<void> retry({required String peerId, required String messageId}) async {
    final thread = state.threadMessages[peerId] ?? const <ChatMessage>[];
    final index = thread.indexWhere((m) => m.id == messageId && m.status == MessageStatus.failed);
    if (index < 0) return;
    final failed = thread[index];
    if (failed.type == MessageType.image) {
      _updateMessageStatus(peerId, messageId, MessageStatus.sending);
      await _deliverImage(peerId, failed.copyWith(status: MessageStatus.sending));
      return;
    }
    // Text or heart: remove the failed bubble and send it again.
    state = state.copyWith(threadMessages: {
      ...state.threadMessages,
      peerId: [...thread]..removeAt(index),
    });
    await sendMessage(peerId: peerId, text: failed.text, type: failed.type);
  }

  void _replaceMessage(String peerId, String messageId, ChatMessage Function(ChatMessage) change) {
    final thread = state.threadMessages[peerId];
    if (thread == null) return;
    state = state.copyWith(threadMessages: {
      ...state.threadMessages,
      peerId: [for (final m in thread) m.id == messageId ? change(m) : m],
    });
  }

  void _updateMessageStatus(
    String peerId,
    String messageId,
    MessageStatus status, {
    String? newId,
  }) {
    final thread = state.threadMessages[peerId];
    if (thread == null) return;

    final updatedThread = thread.map((m) {
      if (m.id == messageId) {
        return m.copyWith(
          id: newId ?? m.id,
          status: status,
        );
      }
      return m;
    }).toList();

    state = state.copyWith(
      threadMessages: {
        ...state.threadMessages,
        peerId: updatedThread,
      },
    );
  }
}

/// Provider for messages state & controller.
final messagesControllerProvider =
    StateNotifierProvider<MessagesController, MessagesState>((ref) {
  return MessagesController(ref);
});

/// Number of chats with unread messages (badge on the Messages button).
final unreadChatsCountProvider = Provider<int>((ref) => ref.watch(messagesControllerProvider).unreadChats);

class _AppLifecycleWatcher with WidgetsBindingObserver {
  _AppLifecycleWatcher(this.onChange);
  final void Function(AppLifecycleState) onChange;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => onChange(state);
}
