import 'package:tivoo/features/explore/domain/models/video_post.dart';

class ExploreStreamModel {
  final String id;
  final String streamerName;
  final String category;
  final String subCategory;
  final String? avatarUrl;
  final String? avatarAssetPath;
  final String? coverImageUrl;
  final String? coverAssetPath;
  final String viewersCount;
  final String diamondsCount;
  final bool isLive;
  final bool isVerified;
  final String? videoAssetPath;
  final String? fallbackVideoUrl;
  final bool isLiked;
  final bool allowDownloads;
  final int commentsCount;
  final bool isFollowingAuthor;

  /// Set when this item is a backend/uploaded video post.
  final VideoPost? post;

  const ExploreStreamModel({
    required this.id,
    required this.streamerName,
    required this.category,
    required this.subCategory,
    this.avatarUrl,
    this.avatarAssetPath,
    this.coverImageUrl,
    this.coverAssetPath,
    this.videoAssetPath,
    this.fallbackVideoUrl,
    required this.viewersCount,
    this.diamondsCount = '0',
    this.isLive = true,
    this.isVerified = false,
    this.isLiked = false,
    this.allowDownloads = true,
    this.commentsCount = 0,
    this.isFollowingAuthor = false,
    this.post,
  });

  ExploreStreamModel copyWith({
    String? id,
    String? streamerName,
    String? category,
    String? subCategory,
    String? avatarUrl,
    String? avatarAssetPath,
    String? coverImageUrl,
    String? coverAssetPath,
    String? videoAssetPath,
    String? fallbackVideoUrl,
    String? viewersCount,
    String? diamondsCount,
    bool? isLive,
    bool? isVerified,
    bool? isLiked,
    bool? allowDownloads,
    int? commentsCount,
    bool? isFollowingAuthor,
    VideoPost? post,
  }) {
    return ExploreStreamModel(
      id: id ?? this.id,
      streamerName: streamerName ?? this.streamerName,
      category: category ?? this.category,
      subCategory: subCategory ?? this.subCategory,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      avatarAssetPath: avatarAssetPath ?? this.avatarAssetPath,
      coverImageUrl: coverImageUrl ?? this.coverImageUrl,
      coverAssetPath: coverAssetPath ?? this.coverAssetPath,
      videoAssetPath: videoAssetPath ?? this.videoAssetPath,
      fallbackVideoUrl: fallbackVideoUrl ?? this.fallbackVideoUrl,
      viewersCount: viewersCount ?? this.viewersCount,
      diamondsCount: diamondsCount ?? this.diamondsCount,
      isLive: isLive ?? this.isLive,
      isVerified: isVerified ?? this.isVerified,
      isLiked: isLiked ?? this.isLiked,
      allowDownloads: allowDownloads ?? this.allowDownloads,
      commentsCount: commentsCount ?? this.commentsCount,
      isFollowingAuthor: isFollowingAuthor ?? this.isFollowingAuthor,
      post: post ?? this.post,
    );
  }
}
