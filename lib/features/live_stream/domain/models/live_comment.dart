enum LiveCommentType {
  chat,
  like,
  star,
  gift,
}

class LiveComment {
  final String id;
  final String userName;
  final String? userAvatarUrl;
  final String? userAssetPath;
  final String message;
  final DateTime timestamp;
  final LiveCommentType type;
  final int? starsCount;
  final bool isReported;

  const LiveComment({
    required this.id,
    required this.userName,
    this.userAvatarUrl,
    this.userAssetPath,
    required this.message,
    required this.timestamp,
    this.type = LiveCommentType.chat,
    this.starsCount,
    this.isReported = false,
  });

  factory LiveComment.fromJson(Map<String, dynamic> json, {String? baseUrl}) {
    var avatar = json['userAvatar']?.toString() ?? json['authorAvatar']?.toString();
    if (avatar != null && baseUrl != null && avatar.startsWith('/')) {
      avatar = '$baseUrl$avatar';
    }
    final msgType = json['messageType']?.toString().toLowerCase() ?? 'chat';
    LiveCommentType type = LiveCommentType.chat;
    if (msgType == 'heart' || msgType == 'like') {
      type = LiveCommentType.like;
    } else if (msgType == 'gift') {
      type = LiveCommentType.gift;
    } else if (msgType == 'star') {
      type = LiveCommentType.star;
    }

    return LiveComment(
      id: json['id']?.toString() ?? '',
      userName: json['userName']?.toString() ?? 'User',
      userAvatarUrl: (avatar != null && avatar.isNotEmpty) ? avatar : null,
      message: json['content']?.toString() ?? json['message']?.toString() ?? '',
      timestamp: json['createdAt'] != null
          ? (DateTime.tryParse(json['createdAt'].toString())?.toLocal() ?? DateTime.now())
          : DateTime.now(),
      type: type,
      starsCount: (json['starsCount'] as num?)?.toInt(),
      isReported: json['isReported'] == true,
    );
  }

  LiveComment copyWith({
    String? id,
    String? userName,
    String? userAvatarUrl,
    String? userAssetPath,
    String? message,
    DateTime? timestamp,
    LiveCommentType? type,
    int? starsCount,
    bool? isReported,
  }) {
    return LiveComment(
      id: id ?? this.id,
      userName: userName ?? this.userName,
      userAvatarUrl: userAvatarUrl ?? this.userAvatarUrl,
      userAssetPath: userAssetPath ?? this.userAssetPath,
      message: message ?? this.message,
      timestamp: timestamp ?? this.timestamp,
      type: type ?? this.type,
      starsCount: starsCount ?? this.starsCount,
      isReported: isReported ?? this.isReported,
    );
  }
}
