import 'dart:io';
import 'dart:typed_data';

import 'package:tivoo/core/config/api_config.dart';
import 'package:tivoo/features/explore/domain/models/video_post.dart';
import 'package:tivoo/features/video_creator/domain/models/reel_edits.dart';
import 'package:tivoo/features/explore/domain/models/post_comment.dart';
import 'package:tivoo/features/explore/data/local_posts_repository.dart';
import 'package:tivoo/features/explore/data/remote_posts_repository.dart';

/// Storage for uploaded video posts. [LocalPostsRepository] keeps them on this device;
/// [RemotePostsRepository] talks to the Tivoo backend so every user sees them.
abstract class PostsRepository {
  /// Paginated Explore feed ('for_you' or 'following'), with optional [category] and search [query].
  /// [seed] mixes the For You order: use a new one per refresh and the same one for its pages.
  Future<List<VideoPost>> fetchFeed({
    String feedType = 'for_you',
    int page = 1,
    int pageSize = 20,
    String? category,
    String? query,
    String? token,
    String? seed,
  });

  /// One reel by id, if the signed-in user may watch it (used to open reels shared in messages).
  Future<VideoPost> fetchVideo(String videoId, {String? token});

  /// Uploads [video] (with optional [thumbnail] and metadata) and returns the created post.
  /// [onProgress] gets 0.0 – 1.0.
  Future<VideoPost> uploadVideo({
    required File video,
    File? thumbnail,
    Uint8List? videoBytes,
    Uint8List? thumbnailBytes,
    String? token,
    required PostAuthor author,
    String caption = '',
    String category = 'Entertainment',
    String audience = 'Public',
    bool allowComments = true,
    bool allowDownloads = true,
    bool allowShare = true,
    String? location,
    String? musicTitle,
    String? musicId,
    double? musicVolume,
    double? originalVolume,
    String? snapLensName,
    List<String> taggedUsernames = const [],
    void Function(double progress)? onProgress,
    ReelEdits? edits,
  });

  Future<void> deletePost(VideoPost post, {String? token});

  /// Toggle like state for a video post against the backend.
  Future<Map<String, dynamic>> toggleLike(String videoId, {String? token});

  /// Increments view counter on the backend and returns updated views count when available.
  Future<int?> recordView(String videoId);

  /// Fetches real comments for [videoId] from MySQL.
  Future<List<PostComment>> fetchComments(
    String videoId, {
    String? token,
    String? currentUserId,
  });

  /// Adds a comment or reply to [videoId] and persists to MySQL.
  Future<PostComment> addComment(
    String videoId,
    String text, {
    String? parentCommentId,
    String? token,
    String? currentUserId,
  });

  /// Toggles like state for [commentId] against POST /api/comments/{commentId}/like.
  Future<Map<String, dynamic>> toggleCommentLike(
    String commentId, {
    String? token,
  });

  /// Deletes [commentId] via DELETE /api/comments/{commentId}.
  Future<void> deleteComment(
    String commentId, {
    String? token,
  });

  /// Stable id for this install, used when unauthenticated.
  Future<String> deviceId();

  /// [refreshToken] returns a new access token after the server rejects the current one.
  factory PostsRepository.create({Future<String?> Function()? refreshToken}) =>
      ApiConfig.hasBackend
          ? RemotePostsRepository(ApiConfig.baseUrl, refreshToken: refreshToken)
          : LocalPostsRepository();
}
