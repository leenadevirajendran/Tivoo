class LeaderboardItem {
  final int rank;
  final String userId;
  final String name;
  final String username;
  final String avatarUrl;
  final int score;
  final int vipLevel;
  final String vipLevelName;

  const LeaderboardItem({
    required this.rank,
    required this.userId,
    required this.name,
    required this.username,
    required this.avatarUrl,
    required this.score,
    this.vipLevel = 1,
    this.vipLevelName = '',
  });

  factory LeaderboardItem.fromJson(Map<String, dynamic> json, {String? baseUrl}) {
    var avatar = json['avatarUrl']?.toString() ?? '';
    if (baseUrl != null && avatar.startsWith('/')) {
      avatar = '$baseUrl$avatar';
    }
    return LeaderboardItem(
      rank: (json['rank'] as num?)?.toInt() ?? 1,
      userId: json['userId']?.toString() ?? '',
      name: json['name']?.toString() ?? 'User',
      username: json['username']?.toString() ?? '',
      avatarUrl: avatar,
      score: (json['score'] as num?)?.toInt() ?? 0,
      vipLevel: (json['vipLevel'] as num?)?.toInt() ?? 1,
      vipLevelName: json['vipLevelName']?.toString() ?? '',
    );
  }
}

class UserVipStatus {
  final String userId;
  final int currentVipLevel;
  final String currentVipName;
  final int totalCoinsSpent;
  final int currentLevelMinSpent;
  final int? nextLevelThreshold;
  final double progressPercent;
  final String badgeUrl;

  const UserVipStatus({
    required this.userId,
    this.currentVipLevel = 1,
    this.currentVipName = 'Bronze',
    this.totalCoinsSpent = 0,
    this.currentLevelMinSpent = 0,
    this.nextLevelThreshold,
    this.progressPercent = 0.0,
    this.badgeUrl = '',
  });

  factory UserVipStatus.fromJson(Map<String, dynamic> json) {
    return UserVipStatus(
      userId: json['userId']?.toString() ?? '',
      currentVipLevel: (json['currentVipLevel'] as num?)?.toInt() ?? 1,
      currentVipName: json['currentVipName']?.toString() ?? 'Bronze',
      totalCoinsSpent: (json['totalCoinsSpent'] as num?)?.toInt() ?? 0,
      currentLevelMinSpent: (json['currentLevelMinSpent'] as num?)?.toInt() ?? 0,
      nextLevelThreshold: (json['nextLevelThreshold'] as num?)?.toInt(),
      progressPercent: (json['progressPercent'] as num?)?.toDouble() ?? 0.0,
      badgeUrl: json['badgeUrl']?.toString() ?? '',
    );
  }
}

class VipTier {
  final int level;
  final String name;
  final int minCoinsSpent;
  final String badgeUrl;
  final String colorHex;
  final List<String> benefits;

  const VipTier({
    required this.level,
    required this.name,
    required this.minCoinsSpent,
    this.badgeUrl = '',
    this.colorHex = '#FFD700',
    this.benefits = const [],
  });

  factory VipTier.fromJson(Map<String, dynamic> json) {
    return VipTier(
      level: (json['level'] as num?)?.toInt() ?? 1,
      name: json['name']?.toString() ?? '',
      minCoinsSpent: (json['minCoinsSpent'] as num?)?.toInt() ?? 0,
      badgeUrl: json['badgeUrl']?.toString() ?? '',
      colorHex: json['colorHex']?.toString() ?? '#FFD700',
      benefits: (json['benefits'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
    );
  }
}
