import 'package:flutter/foundation.dart';

/// Message delivery status for 1-on-1 direct messaging.
enum MessageStatus {
  sending,
  sent,
  delivered,
  read,

  /// Didn't reach the server; the chat offers "Tap to retry".
  failed,
}

/// Message payload type.
enum MessageType {
  text,
  image,
  heart,
  reel,
  roomInvite,
}

/// A chat room invite in a direct message. [isOpen] turns false once the room ends.
@immutable
class RoomInvite {
  final String roomId;
  final String topic;
  final String hostId;
  final String hostName;
  final String hostAvatar;
  final bool isOpen;

  const RoomInvite({
    required this.roomId,
    required this.topic,
    this.hostId = '',
    this.hostName = '',
    this.hostAvatar = '',
    this.isOpen = true,
  });

  static RoomInvite? fromJson(dynamic json, {String baseUrl = ''}) {
    if (json is! Map) return null;
    final id = json['roomId']?.toString() ?? '';
    if (id.isEmpty) return null;
    var avatar = json['hostAvatar']?.toString() ?? '';
    if (avatar.startsWith('/')) avatar = '$baseUrl$avatar';
    return RoomInvite(
      roomId: id,
      topic: json['topic']?.toString() ?? '',
      hostId: json['hostId']?.toString() ?? '',
      hostName: json['hostName']?.toString() ?? '',
      hostAvatar: avatar,
      isOpen: json['isOpen'] != false,
    );
  }
}

/// A reel shared in a direct message. Null on a reel message the viewer can't watch
/// (deleted, private, followers only).
@immutable
class SharedReel {
  final String videoId;
  final String? thumbnailUrl;
  final String caption;
  final String authorId;
  final String authorName;
  final String authorUsername;
  final String authorAvatar;

  const SharedReel({
    required this.videoId,
    this.thumbnailUrl,
    this.caption = '',
    this.authorId = '',
    this.authorName = '',
    this.authorUsername = '',
    this.authorAvatar = '',
  });

  /// Reads the server's `reel` object; relative media paths are resolved against [baseUrl].
  static SharedReel? fromJson(Object? json, {String baseUrl = ''}) {
    if (json is! Map) return null;
    final id = json['videoId']?.toString() ?? '';
    if (id.isEmpty) return null;
    String absolute(Object? v) {
      final s = v?.toString() ?? '';
      return s.startsWith('/') ? '$baseUrl$s' : s;
    }

    final thumb = absolute(json['thumbnailUrl']);
    return SharedReel(
      videoId: id,
      thumbnailUrl: thumb.isEmpty ? null : thumb,
      caption: json['caption']?.toString() ?? '',
      authorId: json['authorId']?.toString() ?? '',
      authorName: json['authorName']?.toString() ?? '',
      authorUsername: json['authorUsername']?.toString() ?? '',
      authorAvatar: absolute(json['authorAvatar']),
    );
  }
}

/// A single direct message in a conversation.
@immutable
class ChatMessage {
  final String id;
  final String conversationId;
  final String senderId;
  final String senderName;
  final String senderAvatar;
  final String text;
  final DateTime timestamp;
  final bool isMe;
  final MessageStatus status;
  final MessageType type;
  final String? mediaPath;

  /// Set on [MessageType.reel] messages the viewer may watch.
  final SharedReel? reel;

  /// Set on [MessageType.roomInvite] messages.
  final RoomInvite? roomInvite;

  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.senderName,
    required this.senderAvatar,
    required this.text,
    required this.timestamp,
    required this.isMe,
    this.status = MessageStatus.delivered,
    this.type = MessageType.text,
    this.mediaPath,
    this.reel,
    this.roomInvite,
  });

  ChatMessage copyWith({
    String? id,
    String? conversationId,
    String? senderId,
    String? senderName,
    String? senderAvatar,
    String? text,
    DateTime? timestamp,
    bool? isMe,
    MessageStatus? status,
    MessageType? type,
    String? mediaPath,
    SharedReel? reel,
    RoomInvite? roomInvite,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      conversationId: conversationId ?? this.conversationId,
      senderId: senderId ?? this.senderId,
      senderName: senderName ?? this.senderName,
      senderAvatar: senderAvatar ?? this.senderAvatar,
      text: text ?? this.text,
      timestamp: timestamp ?? this.timestamp,
      isMe: isMe ?? this.isMe,
      status: status ?? this.status,
      type: type ?? this.type,
      mediaPath: mediaPath ?? this.mediaPath,
      reel: reel ?? this.reel,
      roomInvite: roomInvite ?? this.roomInvite,
    );
  }
}

/// Conversation summary item displayed in the Messages Inbox.
@immutable
class ChatConversation {
  final String id;
  final String peerId;
  final String peerName;
  final String peerUsername;
  final String peerAvatar;
  final bool isVerified;
  /// Had the app open in the last 2 minutes (server `peerOnline`).
  final bool isOnline;

  /// When they last had the app open; null when hidden or more than 24 hours ago.
  final DateTime? lastActiveAt;
  final String lastMessage;
  final DateTime lastMessageTime;
  final int unreadCount;
  final bool requiresFollow;

  const ChatConversation({
    required this.id,
    required this.peerId,
    required this.peerName,
    required this.peerUsername,
    required this.peerAvatar,
    this.isVerified = false,
    this.isOnline = false,
    this.lastActiveAt,
    required this.lastMessage,
    required this.lastMessageTime,
    this.unreadCount = 0,
    this.requiresFollow = false,
  });

  ChatConversation copyWith({
    String? id,
    String? peerId,
    String? peerName,
    String? peerUsername,
    String? peerAvatar,
    bool? isVerified,
    bool? isOnline,
    String? lastMessage,
    DateTime? lastMessageTime,
    int? unreadCount,
    bool? requiresFollow,
  }) {
    return ChatConversation(
      id: id ?? this.id,
      peerId: peerId ?? this.peerId,
      peerName: peerName ?? this.peerName,
      peerUsername: peerUsername ?? this.peerUsername,
      peerAvatar: peerAvatar ?? this.peerAvatar,
      isVerified: isVerified ?? this.isVerified,
      isOnline: isOnline ?? this.isOnline,
      lastActiveAt: lastActiveAt,
      lastMessage: lastMessage ?? this.lastMessage,
      lastMessageTime: lastMessageTime ?? this.lastMessageTime,
      unreadCount: unreadCount ?? this.unreadCount,
      requiresFollow: requiresFollow ?? this.requiresFollow,
    );
  }
}

/// Where the "N new messages" divider goes when a chat opens with [unread] unread messages:
/// the index of the oldest of the last [unread] messages the other person sent, or -1.
int firstUnreadIndex(List<ChatMessage> thread, int unread) {
  if (unread <= 0) return -1;
  var seen = 0;
  for (var i = thread.length - 1; i >= 0; i--) {
    if (thread[i].isMe) continue;
    seen++;
    if (seen == unread) return i;
  }
  // Fewer loaded than unread: start at the oldest loaded message from them.
  return thread.indexWhere((m) => !m.isMe);
}

/// "Active now", "Active 12m ago", "Active 3h ago", or null when there is nothing to show
/// (hidden, or more than 24 hours ago), like Instagram.
String? activityLabel({required bool isOnline, DateTime? lastActiveAt, DateTime? now}) {
  if (isOnline) return 'Active now';
  if (lastActiveAt == null) return null;
  final ago = (now ?? DateTime.now()).difference(lastActiveAt);
  if (ago.inMinutes < 2) return 'Active now';
  if (ago.inMinutes < 60) return 'Active ${ago.inMinutes}m ago';
  if (ago.inHours < 24) return 'Active ${ago.inHours}h ago';
  return null;
}
