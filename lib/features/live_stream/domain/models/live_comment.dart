import '../../../../core/config/api_config.dart';
import '../../../../core/utils/server_time.dart';

enum LiveCommentType {
  chat,
  like,
  star,
  gift,
}

class LiveComment {
  final String id;
  final String? senderId;
  final String userName;
  final String? userAvatarUrl;
  final String? userAssetPath;
  final String message;
  final DateTime timestamp;
  final LiveCommentType type;
  final int? starsCount;
  final bool isReported;
  final bool isBarrage;

  /// Pinned to the top of the live by the host (backend `isPinned`).
  final bool isPinned;

  /// Sender has the verified tick (backend `senderVerified`).
  final bool senderVerified;

  /// Sender's gifter level from the server (`senderGifterLevel`, or `senderVipLevel` on gifts); 0 = none.
  final int gifterLevel;

  const LiveComment({
    required this.id,
    this.senderId,
    required this.userName,
    this.userAvatarUrl,
    this.userAssetPath,
    required this.message,
    required this.timestamp,
    this.type = LiveCommentType.chat,
    this.starsCount,
    this.isReported = false,
    this.isBarrage = false,
    this.isPinned = false,
    this.senderVerified = false,
    this.gifterLevel = 0,
  });

  factory LiveComment.fromJson(Map<String, dynamic> json, {String? baseUrl}) {
    final rawAvatar = json['senderAvatar']?.toString() ??
        json['userAvatar']?.toString() ??
        json['authorAvatar']?.toString();
    var avatar = ApiConfig.resolveMediaUrl(rawAvatar);
    if (avatar.isEmpty && rawAvatar != null && rawAvatar.startsWith('/') && baseUrl != null) {
      avatar = '$baseUrl$rawAvatar';
    }

    final senderUsername = (json['senderUsername']?.toString() ?? '').trim();
    final senderName = (json['senderName']?.toString() ?? '').trim();
    final legacyName = (json['userName']?.toString() ?? '').trim();

    String resolvedName = 'Tivoo user';
    if (senderUsername.isNotEmpty && senderUsername.toLowerCase() != 'viewer') {
      resolvedName = senderUsername;
    } else if (senderName.isNotEmpty && senderName.toLowerCase() != 'viewer') {
      resolvedName = senderName;
    } else if (legacyName.isNotEmpty) {
      resolvedName = legacyName;
    }

    final msgType = json['messageType']?.toString().toLowerCase() ?? 'chat';
    LiveCommentType type = LiveCommentType.chat;
    var barrage = false;
    if (msgType == 'heart' || msgType == 'like') {
      type = LiveCommentType.like;
    } else if (msgType == 'gift') {
      type = LiveCommentType.gift;
    } else if (msgType == 'star') {
      type = LiveCommentType.star;
    } else if (msgType == 'barrage') {
      barrage = true;
    }

    return LiveComment(
      id: json['id']?.toString() ?? '',
      senderId: json['senderId']?.toString(),
      userName: resolvedName,
      userAvatarUrl: avatar.isNotEmpty ? avatar : null,
      message: json['content']?.toString() ?? json['message']?.toString() ?? '',
      timestamp: json['createdAt'] != null
          ? (parseServerTime(json['createdAt']) ?? DateTime.now())
          : DateTime.now(),
      type: type,
      starsCount: (json['starsCount'] as num?)?.toInt(),
      isReported: json['isReported'] == true,
      isBarrage: barrage,
      isPinned: json['isPinned'] == true,
      senderVerified: json['senderVerified'] == true,
      gifterLevel: (json['senderGifterLevel'] as num?)?.toInt() ?? 0,
    );
  }

  LiveComment copyWith({
    String? id,
    String? senderId,
    String? userName,
    String? userAvatarUrl,
    String? userAssetPath,
    String? message,
    DateTime? timestamp,
    LiveCommentType? type,
    int? starsCount,
    bool? isReported,
    bool? isBarrage,
    bool? isPinned,
    bool? senderVerified,
    int? gifterLevel,
  }) {
    return LiveComment(
      id: id ?? this.id,
      senderId: senderId ?? this.senderId,
      userName: userName ?? this.userName,
      userAvatarUrl: userAvatarUrl ?? this.userAvatarUrl,
      userAssetPath: userAssetPath ?? this.userAssetPath,
      message: message ?? this.message,
      timestamp: timestamp ?? this.timestamp,
      type: type ?? this.type,
      starsCount: starsCount ?? this.starsCount,
      isReported: isReported ?? this.isReported,
      isBarrage: isBarrage ?? this.isBarrage,
      isPinned: isPinned ?? this.isPinned,
      senderVerified: senderVerified ?? this.senderVerified,
      gifterLevel: gifterLevel ?? this.gifterLevel,
    );
  }
}
