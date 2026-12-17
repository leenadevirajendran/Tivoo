import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/explore_stream_model.dart';
import '../../domain/models/video_post.dart';
import 'posts_controller.dart';

/// Search text for the Explore feed.
final exploreSearchProvider = StateProvider<String>((ref) => '');

/// Converts a backend [VideoPost] into an [ExploreStreamModel] for full-screen Reels playback.
ExploreStreamModel postToExploreStream(VideoPost post) {
  final avatarIsAsset = post.authorAvatar.startsWith('assets/');
  final parts = <String>[];
  if (post.caption.trim().isNotEmpty) {
    parts.add(post.caption.trim());
  } else {
    parts.add('@${post.authorUsername}');
  }
  final primaryUrl = post.playbackUrl;
  String? fallbackUrl;
  if (primaryUrl == post.videoUrl) {
    if (post.hlsUrl != null && post.hlsUrl!.isNotEmpty && post.hlsUrl != primaryUrl) {
      fallbackUrl = post.hlsUrl;
    }
  } else if (post.videoUrl.isNotEmpty && post.videoUrl != primaryUrl) {
    fallbackUrl = post.videoUrl;
  }
  return ExploreStreamModel(
    id: post.id,
    streamerName: post.authorName,
    category: post.category,
    subCategory: parts.join(' '),
    avatarAssetPath: avatarIsAsset ? post.authorAvatar : null,
    avatarUrl: avatarIsAsset || post.authorAvatar.isEmpty ? null : post.authorAvatar,
    coverImageUrl: post.thumbnailUrl,
    videoAssetPath: primaryUrl,
    fallbackVideoUrl: fallbackUrl,
    viewersCount: post.formattedViews,
    diamondsCount: '${post.likes}',
    isLive: false,
    isVerified: post.authorVerified,
    isLiked: post.isLiked,
    allowDownloads: post.allowDownloads,
    commentsCount: post.commentsCount,
    isFollowingAuthor: post.isFollowingAuthor,
    post: post,
  );
}

/// Real backend reels filtered by [exploreSearchProvider].
final exploreStreamsProvider = Provider<List<ExploreStreamModel>>((ref) {
  final query = ref.watch(exploreSearchProvider).trim().toLowerCase();
  final posts = ref.watch(postsControllerProvider).posts;

  final filtered = query.isEmpty
      ? posts
      : posts.where(
          (p) =>
              p.caption.toLowerCase().contains(query) ||
              p.authorName.toLowerCase().contains(query) ||
              p.authorUsername.toLowerCase().contains(query) ||
              p.category.toLowerCase().contains(query) ||
              p.hashtags.any((h) => h.toLowerCase().contains(query)),
        );

  return filtered.map(postToExploreStream).toList();
});
