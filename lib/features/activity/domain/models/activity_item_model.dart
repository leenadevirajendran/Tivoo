enum ActivityType {
  liveNow,
  like,
  comment,
  mention,
  follow,
  followRequest,
  followAccepted,
  topGifter,
  milestone,
  gift,
  wentLive,
  familyJoinRequest,

  /// Someone invited you to their chat room; tapping opens the room.
  roomInvite,
}

class ActivityItemModel {
  final String id;
  final ActivityType type;
  final String rawType;
  final String userName;
  final String? actorId;
  final String? actorUsername;
  final String? userAvatarUrl;
  final String? userAvatarAsset;
  final String title;
  final String? subtitle;
  final String? subSubtitle;
  final String timeAgo;

  /// When it happened (null for old items without a time). Used for Today / Yesterday headings.
  final DateTime? createdAt;
  final String? previewImageUrl;
  final String? previewAssetPath;
  final String? viewersCount;
  final String? likesCount;
  final String? giftMultiplier;
  final bool isLive;
  final bool isFollowing;
  final bool isRead;
  final String category;
  final String? requestId;
  final String? applicantId;
  final String? familyName;
  final String? videoId;
  final String? roomId;
  final String? battleId;
  final String? conversationId;

  const ActivityItemModel({
    required this.id,
    required this.type,
    this.rawType = '',
    required this.userName,
    this.actorId,
    this.actorUsername,
    this.userAvatarUrl,
    this.userAvatarAsset,
    required this.title,
    this.subtitle,
    this.subSubtitle,
    required this.timeAgo,
    this.createdAt,
    this.previewImageUrl,
    this.previewAssetPath,
    this.viewersCount,
    this.likesCount,
    this.giftMultiplier,
    this.isLive = false,
    this.isFollowing = false,
    this.isRead = false,
    this.category = 'All',
    this.requestId,
    this.applicantId,
    this.familyName,
    this.videoId,
    this.roomId,
    this.battleId,
    this.conversationId,
  });

  ActivityItemModel copyWith({
    String? id,
    ActivityType? type,
    String? rawType,
    String? userName,
    String? actorId,
    String? actorUsername,
    String? userAvatarUrl,
    String? userAvatarAsset,
    String? title,
    String? subtitle,
    String? subSubtitle,
    String? timeAgo,
    DateTime? createdAt,
    String? previewImageUrl,
    String? previewAssetPath,
    String? viewersCount,
    String? likesCount,
    String? giftMultiplier,
    bool? isLive,
    bool? isFollowing,
    bool? isRead,
    String? category,
    String? requestId,
    String? applicantId,
    String? familyName,
    String? videoId,
    String? roomId,
    String? battleId,
    String? conversationId,
  }) {
    return ActivityItemModel(
      id: id ?? this.id,
      type: type ?? this.type,
      rawType: rawType ?? this.rawType,
      userName: userName ?? this.userName,
      actorId: actorId ?? this.actorId,
      actorUsername: actorUsername ?? this.actorUsername,
      userAvatarUrl: userAvatarUrl ?? this.userAvatarUrl,
      userAvatarAsset: userAvatarAsset ?? this.userAvatarAsset,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      subSubtitle: subSubtitle ?? this.subSubtitle,
      timeAgo: timeAgo ?? this.timeAgo,
      createdAt: createdAt ?? this.createdAt,
      previewImageUrl: previewImageUrl ?? this.previewImageUrl,
      previewAssetPath: previewAssetPath ?? this.previewAssetPath,
      viewersCount: viewersCount ?? this.viewersCount,
      likesCount: likesCount ?? this.likesCount,
      giftMultiplier: giftMultiplier ?? this.giftMultiplier,
      isLive: isLive ?? this.isLive,
      isFollowing: isFollowing ?? this.isFollowing,
      isRead: isRead ?? this.isRead,
      category: category ?? this.category,
      requestId: requestId ?? this.requestId,
      applicantId: applicantId ?? this.applicantId,
      familyName: familyName ?? this.familyName,
      videoId: videoId ?? this.videoId,
      roomId: roomId ?? this.roomId,
      battleId: battleId ?? this.battleId,
      conversationId: conversationId ?? this.conversationId,
    );
  }
}

/// Instagram-style heading for a notification: Today, Yesterday, This week, This month, Earlier.
String activitySection(DateTime? when, DateTime now) {
  if (when == null) return 'Earlier';
  final local = when.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final daysAgo = today.difference(day).inDays;
  if (daysAgo <= 0) return 'Today';
  if (daysAgo == 1) return 'Yesterday';
  if (daysAgo < 7) return 'This week';
  if (daysAgo < 30) return 'This month';
  return 'Earlier';
}
