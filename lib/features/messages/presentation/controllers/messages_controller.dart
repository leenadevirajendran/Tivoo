import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/config/api_config.dart';
import '../../../../core/network/tivoo_http_client.dart';
import '../../../../core/services/session_storage.dart';
import '../../../../core/services/tivoo_websocket_service.dart';
import '../../../auth/presentation/controllers/auth_controller.dart';
import '../../domain/models/chat_message.dart';
import '../../domain/models/message_privacy_settings.dart';
import '../../../../core/utils/server_time.dart';

/// State of the Messages feature.
class MessagesState {
  final List<ChatConversation> conversations;
  final Map<String, List<ChatMessage>> threadMessages;
  final MessagePrivacySettings privacySettings;
  final String searchQuery;
  final bool isLoading;

  const MessagesState({
    this.conversations = const [],
    this.threadMessages = const {},
    this.privacySettings = const MessagePrivacySettings(
      mode: MessagePrivacyMode.everyone,
    ),
    this.searchQuery = '',
    this.isLoading = false,
  });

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
  }) {
    return MessagesState(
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
  TivooWebSocketClient? _dmWsClient;

  MessagesController([this._ref]) : super(const MessagesState()) {
    if (_ref != null) {
      fetchConversations();
      _initDmWebSocket();
    }
  }

  Future<void> _initDmWebSocket() async {
    String? token = _ref?.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) {
      token = await SessionStorage.getAccessToken();
    }
    if (token == null || token.isEmpty) return;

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
            fetchThreadMessages(peerId);
            fetchConversations();
          }
        }
      },
    );
  }

  @override
  void dispose() {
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
      final res = await TivooHttpClient.instance.get(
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
      final res = await TivooHttpClient.instance.get(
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

          final currentMap = Map<String, List<ChatMessage>>.from(state.threadMessages);
          currentMap[peerId] = messages;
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
      text: m['content']?.toString() ?? '',
      timestamp: parseServerTime(m['createdAt']) ?? DateTime.now(),
      isMe: isMe,
      status: m['isRead'] == true ? MessageStatus.read : MessageStatus.delivered,
      type: type,
      mediaPath: type == MessageType.reel ? null : m['mediaUrl']?.toString(),
      reel: type == MessageType.reel ? SharedReel.fromJson(m['reel'], baseUrl: ApiConfig.baseUrl) : null,
    );
  }

  /// Sends a reel to [peerId] as a direct message. Returns null on success, or a message to show.
  Future<String?> sendReel({required String peerId, required String videoId}) async {
    String? token = _ref?.read(authControllerProvider).accessToken;
    if (token == null || token.isEmpty) token = await SessionStorage.getAccessToken();
    if (token == null || token.isEmpty) return 'Please log in to send reels.';

    try {
      final res = await TivooHttpClient.instance.post(
        Uri.parse('${ApiConfig.baseUrl}/api/dm/with/${Uri.encodeComponent(peerId)}/messages'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'messageType': 'reel', 'videoId': videoId}),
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
      isOnline: true,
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
    if (text.trim().isEmpty && mediaPath == null && type != MessageType.heart) {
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
      mediaPath: mediaPath,
    );

    final currentThread = List<ChatMessage>.from(state.threadMessages[peerId] ?? []);
    currentThread.add(userMessage);

    final previewText = type == MessageType.heart
        ? '❤️ Heart'
        : mediaPath != null
            ? '📷 Photo'
            : text.trim();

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
        final res = await TivooHttpClient.instance.post(
          url,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode({
            'content': userMessage.text,
            'messageType': type == MessageType.heart ? 'heart' : 'text',
            'mediaUrl': mediaPath,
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

    _updateMessageStatus(peerId, tempId, MessageStatus.delivered);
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
