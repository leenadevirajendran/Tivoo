import '../../../../core/utils/server_time.dart';
import '../../../../core/config/api_config.dart';

enum ProfileMediaType { video, image }

class ProfileMediaPost {
  final String id;
  final ProfileMediaType type;
  final String title;
  final String mediaUrl;
  final String duration;
  final String viewsCount;
  final String likesCount;
  final DateTime createdAt;

  const ProfileMediaPost({
    required this.id,
    required this.type,
    required this.title,
    required this.mediaUrl,
    this.duration = '0s',
    this.viewsCount = '0',
    this.likesCount = '0',
    required this.createdAt,
  });

  ProfileMediaPost copyWith({
    String? id,
    ProfileMediaType? type,
    String? title,
    String? mediaUrl,
    String? duration,
    String? viewsCount,
    String? likesCount,
    DateTime? createdAt,
  }) {
    return ProfileMediaPost(
      id: id ?? this.id,
      type: type ?? this.type,
      title: title ?? this.title,
      mediaUrl: mediaUrl ?? this.mediaUrl,
      duration: duration ?? this.duration,
      viewsCount: viewsCount ?? this.viewsCount,
      likesCount: likesCount ?? this.likesCount,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

class UserProfileModel {
  final String id;
  final String name;
  final String username;
  final String bio;
  final String aboutMe;
  final List<String> links;
  final String gender;
  final DateTime? dateOfBirth;
  final String category;
  final String avatarUrl;
  final String coverBackgroundUrl;
  final String email;
  final String phoneNumber;
  final List<String> roles;
  final bool isVerified;

  /// Gifter level from coins spent on gifts (0 = none yet). Set by the server only.
  final int gifterLevel;
  final bool isPrivate;
  /// Had the app open in the last 2 minutes (always true for your own profile).
  final bool isOnline;

  /// When they last had the app open; null when hidden or more than 24 hours ago.
  final DateTime? lastActiveAt;
  final int postsCount;
  final int followingCount;
  final String followersCount;
  final int followersCountNum;
  final String likesCount;
  final int likesCountNum;
  final int liveStreamsCount;
  final String totalViews;
  final String followStatus;

  /// Only about the person viewing: they put this account on Close Friends / muted it.
  final bool isCloseFriend;
  final bool isMuted;
  final DateTime? createdAt;
  final List<ProfileMediaPost> posts;

  const UserProfileModel({
    required this.id,
    required this.name,
    required this.username,
    required this.bio,
    required this.aboutMe,
    this.links = const [],
    this.gender = '',
    this.dateOfBirth,
    this.category = '',
    required this.avatarUrl,
    required this.coverBackgroundUrl,
    this.email = '',
    this.phoneNumber = '',
    this.roles = const ['Creator'],
    this.isVerified = false,
    this.gifterLevel = 0,
    this.isPrivate = false,
    this.isOnline = true,
    this.lastActiveAt,
    this.postsCount = 0,
    required this.followingCount,
    required this.followersCount,
    this.followersCountNum = 0,
    required this.likesCount,
    this.likesCountNum = 0,
    required this.liveStreamsCount,
    required this.totalViews,
    this.followStatus = 'notFollowing',
    this.isCloseFriend = false,
    this.isMuted = false,
    this.createdAt,
    required this.posts,
  });

  factory UserProfileModel.empty() => const UserProfileModel(
    id: '',
    name: '',
    username: '',
    bio: '',
    aboutMe: '',
    links: [],
    gender: '',
    dateOfBirth: null,
    category: '',
    avatarUrl: '',
    coverBackgroundUrl: '',
    email: '',
    phoneNumber: '',
    roles: ['Creator'],
    isVerified: false,
    isPrivate: false,
    isOnline: true,
    postsCount: 0,
    followingCount: 0,
    followersCount: '0',
    followersCountNum: 0,
    likesCount: '0',
    likesCountNum: 0,
    liveStreamsCount: 0,
    totalViews: '0',
    followStatus: 'notFollowing',
    posts: [],
  );

  String get formattedDateOfBirth {
    final dob = dateOfBirth;
    if (dob == null) return '';
    final y = dob.year.toString().padLeft(4, '0');
    final m = dob.month.toString().padLeft(2, '0');
    final d = dob.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  UserProfileModel copyWith({
    String? id,
    String? name,
    String? username,
    String? bio,
    String? aboutMe,
    List<String>? links,
    String? gender,
    DateTime? dateOfBirth,
    bool clearDateOfBirth = false,
    String? category,
    String? avatarUrl,
    String? coverBackgroundUrl,
    String? email,
    String? phoneNumber,
    List<String>? roles,
    bool? isVerified,
    int? gifterLevel,
    bool? isPrivate,
    bool? isOnline,
    int? postsCount,
    int? followingCount,
    String? followersCount,
    int? followersCountNum,
    String? likesCount,
    int? likesCountNum,
    int? liveStreamsCount,
    String? totalViews,
    String? followStatus,
    List<ProfileMediaPost>? posts,
  }) {
    return UserProfileModel(
      id: id ?? this.id,
      name: name ?? this.name,
      username: username ?? this.username,
      bio: bio ?? this.bio,
      aboutMe: aboutMe ?? this.aboutMe,
      links: links ?? this.links,
      gender: gender ?? this.gender,
      dateOfBirth: clearDateOfBirth ? null : (dateOfBirth ?? this.dateOfBirth),
      category: category ?? this.category,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      coverBackgroundUrl: coverBackgroundUrl ?? this.coverBackgroundUrl,
      email: email ?? this.email,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      roles: roles ?? this.roles,
      isVerified: isVerified ?? this.isVerified,
      gifterLevel: gifterLevel ?? this.gifterLevel,
      isPrivate: isPrivate ?? this.isPrivate,
      isOnline: isOnline ?? this.isOnline,
      lastActiveAt: lastActiveAt,
      postsCount: postsCount ?? this.postsCount,
      followingCount: followingCount ?? this.followingCount,
      followersCount: followersCount ?? this.followersCount,
      followersCountNum: followersCountNum ?? this.followersCountNum,
      likesCount: likesCount ?? this.likesCount,
      likesCountNum: likesCountNum ?? this.likesCountNum,
      liveStreamsCount: liveStreamsCount ?? this.liveStreamsCount,
      totalViews: totalViews ?? this.totalViews,
      followStatus: followStatus ?? this.followStatus,
      isCloseFriend: isCloseFriend,
      isMuted: isMuted,
      createdAt: createdAt,
      posts: posts ?? this.posts,
    );
  }

  factory UserProfileModel.fromJson(
    Map<String, dynamic> json, {
    List<ProfileMediaPost> posts = const [],
  }) {
    String avatar = json['avatarUrl']?.toString() ?? '';
    if (avatar.startsWith('/')) {
      avatar = '${ApiConfig.baseUrl}$avatar';
    }
    String cover = json['coverBackgroundUrl']?.toString() ?? '';
    if (cover.startsWith('/')) {
      cover = '${ApiConfig.baseUrl}$cover';
    }

    final rawLinks = json['links'];
    final parsedLinks = rawLinks is List
        ? rawLinks
              .map((e) => e?.toString().trim() ?? '')
              .where((e) => e.isNotEmpty)
              .toList()
        : const <String>[];

    final rawDob = json['dateOfBirth']?.toString().trim() ?? '';
    final parsedDob = rawDob.isEmpty ? null : DateTime.tryParse(rawDob);

    return UserProfileModel(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      bio: json['bio']?.toString() ?? '',
      aboutMe: json['aboutMe']?.toString() ?? '',
      links: parsedLinks,
      gender: json['gender']?.toString() ?? '',
      dateOfBirth: parsedDob,
      category: json['category']?.toString() ?? '',
      avatarUrl: avatar,
      coverBackgroundUrl: cover,
      email: json['email']?.toString() ?? '',
      phoneNumber: json['phoneNumber']?.toString() ?? '',
      roles:
          (json['roles'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const ['Creator'],
      isVerified: json['isVerified'] == true,
      gifterLevel: (json['gifterLevel'] as num?)?.toInt() ?? 0,
      isPrivate: json['isPrivate'] == true,
      isOnline: json['isOnline'] == true,
      lastActiveAt: parseServerTime(json['lastActiveAt']),
      postsCount: (json['postsCount'] as num?)?.toInt() ?? posts.length,
      followingCount: (json['followingCount'] as num?)?.toInt() ?? 0,
      followersCount: json['followersCount']?.toString() ?? '0',
      followersCountNum: (json['followersCountNum'] as num?)?.toInt() ?? 0,
      likesCount: json['likesCount']?.toString() ?? '0',
      likesCountNum: (json['likesCountNum'] as num?)?.toInt() ?? 0,
      liveStreamsCount: (json['liveStreamsCount'] as num?)?.toInt() ?? 0,
      totalViews: json['totalViews']?.toString() ?? '0',
      followStatus: json['followStatus']?.toString() ?? 'notFollowing',
      isCloseFriend: json['isCloseFriend'] == true,
      isMuted: json['isMuted'] == true,
      createdAt: parseServerTime(json['createdAt']),
      posts: posts,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'username': username,
    'bio': bio,
    'aboutMe': aboutMe,
    'links': links,
    'gender': gender,
    'dateOfBirth': dateOfBirth != null ? formattedDateOfBirth : null,
    'category': category,
    'avatarUrl': avatarUrl,
    'coverBackgroundUrl': coverBackgroundUrl,
    'email': email,
    'phoneNumber': phoneNumber,
    'roles': roles,
    'isVerified': isVerified,
    'gifterLevel': gifterLevel,
    'isPrivate': isPrivate,
    'isOnline': isOnline,
    if (lastActiveAt != null) 'lastActiveAt': lastActiveAt!.toUtc().toIso8601String(),
    'postsCount': postsCount,
    'followingCount': followingCount,
    'followersCount': followersCount,
    'followersCountNum': followersCountNum,
    'likesCount': likesCount,
    'likesCountNum': likesCountNum,
    'liveStreamsCount': liveStreamsCount,
    'totalViews': totalViews,
    'followStatus': followStatus,
    'isCloseFriend': isCloseFriend,
    'isMuted': isMuted,
    'createdAt': createdAt?.toUtc().toIso8601String(),
  };
}
