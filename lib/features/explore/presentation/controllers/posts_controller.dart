import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:tivoo/core/config/api_config.dart';
import 'package:tivoo/core/services/session_storage.dart';
import 'package:tivoo/features/auth/presentation/controllers/auth_controller.dart';
import 'package:tivoo/features/profile/presentation/controllers/profile_controller.dart';
import 'package:tivoo/features/explore/data/posts_repository.dart';
import 'package:tivoo/features/explore/data/video_processor.dart';
import 'package:tivoo/features/explore/domain/models/video_post.dart';

enum UploadStep { converting, uploading }

class PostsState {
  /// Currently loaded posts for [activeFeedType], newest/ranked first.
  final List<VideoPost> posts;

  /// Authenticated user ID (falls back to device ID only if unauthenticated).
  final String? myId;
  final String activeFeedType; // 'for_you' | 'following'
  final int page;
  final bool hasMore;
  final bool isLoading;
  final bool isLoadingMore;
  final String? loadError;

  const PostsState({
    this.posts = const [],
    this.myId,
    this.activeFeedType = 'for_you',
    this.page = 1,
    this.hasMore = true,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.loadError,
  });

  List<VideoPost> get myPosts =>
      myId == null ? const [] : posts.where((p) => p.authorId == myId).toList();

  bool isMine(VideoPost post) =>
      myId != null && myId!.isNotEmpty && post.authorId == myId;

  PostsState copyWith({
    List<VideoPost>? posts,
    String? myId,
    String? activeFeedType,
    int? page,
    bool? hasMore,
    bool? isLoading,
    bool? isLoadingMore,
    String? loadError,
    bool clearError = false,
  }) {
    return PostsState(
      posts: posts ?? this.posts,
      myId: myId ?? this.myId,
      activeFeedType: activeFeedType ?? this.activeFeedType,
      page: page ?? this.page,
      hasMore: hasMore ?? this.hasMore,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      loadError: clearError ? null : (loadError ?? this.loadError),
    );
  }
}

class PostsController extends StateNotifier<PostsState> {
  final Ref _ref;
  final PostsRepository _repo;
  static const int _pageSize = 20;

  /// Bumped when the feed is reloaded, so late answers for an older feed or search are ignored.
  int _generation = 0;

  /// Bumped by likes, uploads and deletes, so a background sync that started earlier
  /// can't overwrite them with older server data.
  int _localChanges = 0;

  PostsController(this._ref, this._repo) : super(const PostsState()) {
    refresh();
  }

  Future<String?> _resolveToken() async {
    final token = _ref.read(authControllerProvider).accessToken;
    if (token != null && token.isNotEmpty) return token;
    return SessionStorage.getAccessToken();
  }

  Future<String?> _resolveMyId() async {
    final authId = _ref.read(authControllerProvider).currentUser?.id;
    if (authId != null && authId.isNotEmpty) return authId;
    final profileId = _ref.read(profileControllerProvider).profile.id;
    if (profileId.isNotEmpty) return profileId;
    if (state.myId != null && state.myId!.isNotEmpty) return state.myId;
    return _repo.deviceId();
  }

  static String formatError(Object e) {
    var msg = e.toString().replaceFirst('HttpException: ', '').trim();
    if (msg.isEmpty || msg.toLowerCase() == 'null') {
      return 'Something went wrong. Please try again.';
    }
    if (msg.toLowerCase().contains('socketexception') ||
        msg.toLowerCase().contains('clientexception') ||
        msg.toLowerCase().contains('failed host lookup') ||
        msg.toLowerCase().contains('timed out') ||
        msg.toLowerCase().contains('timeout')) {
      return 'Unable to reach server. Please check your internet connection.';
    }
    return msg;
  }

  Future<void> switchFeed(String feedType, {String? query}) async {
    if (state.activeFeedType == feedType &&
        state.posts.isNotEmpty &&
        state.loadError == null &&
        (query == null || query.isEmpty)) {
      return;
    }
    state = state.copyWith(
      activeFeedType: feedType,
      posts: const [],
      page: 1,
      hasMore: true,
      clearError: true,
    );
    await refresh(feedType: feedType, query: query);
  }

  /// Reloads the feed. With [silent], posts already on screen keep their position: counts are
  /// updated in place and new reels are added at the end, so the playing reel never jumps.
  Future<void> refresh({String? feedType, String? query, bool silent = false}) async {
    final targetFeed = feedType ?? state.activeFeedType;
    final merge = silent && state.posts.isNotEmpty && targetFeed == state.activeFeedType;
    if (!merge) {
      _generation++;
      state = state.copyWith(
        activeFeedType: targetFeed,
        isLoading: true,
        clearError: true,
      );
    }
    final generation = _generation;
    final localChanges = _localChanges;
    try {
      final token = await _resolveToken();
      final myId = await _resolveMyId();
      final posts = await _repo.fetchFeed(
        feedType: targetFeed,
        page: 1,
        pageSize: _pageSize,
        query: query,
        token: token,
      );
      if (!mounted || generation != _generation) return;
      if (merge) {
        if (localChanges != _localChanges) return;
        final fresh = {for (final p in posts) p.id: p};
        state = state.copyWith(
          posts: [for (final p in state.posts) fresh.remove(p.id) ?? p, ...fresh.values],
          myId: myId,
          clearError: true,
        );
        return;
      }
      state = state.copyWith(
        posts: posts,
        myId: myId,
        activeFeedType: targetFeed,
        page: 1,
        hasMore: posts.length >= _pageSize,
        isLoading: false,
        isLoadingMore: false,
        clearError: true,
      );
    } catch (e) {
      if (!mounted || generation != _generation || merge) return;
      state = state.copyWith(
        isLoading: false,
        isLoadingMore: false,
        loadError: formatError(e),
      );
    }
  }

  /// Takes a blocked creator's reels off the screen right away. The server hides them after that.
  void hideAuthor(String authorId) {
    _localChanges++;
    state = state.copyWith(
      posts: [for (final p in state.posts) if (p.authorId != authorId) p],
    );
  }

  Future<void> loadMore({String? query}) async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;
    final nextPage = state.page + 1;
    final generation = _generation;
    state = state.copyWith(isLoadingMore: true);
    try {
      final token = await _resolveToken();
      final more = await _repo.fetchFeed(
        feedType: state.activeFeedType,
        page: nextPage,
        pageSize: _pageSize,
        query: query,
        token: token,
      );
      if (!mounted || generation != _generation) return;
      final existingIds = state.posts.map((p) => p.id).toSet();
      final appended = more.where((p) => !existingIds.contains(p.id)).toList();
      state = state.copyWith(
        posts: [...state.posts, ...appended],
        page: nextPage,
        hasMore: more.length >= _pageSize,
        isLoadingMore: false,
      );
    } catch (_) {
      if (!mounted || generation != _generation) return;
      state = state.copyWith(isLoadingMore: false);
    }
  }

  /// Toggle like on [videoId] against POST /api/videos/{id}/like with optimistic update
  /// and rollback on error. Returns null on success, or a readable error message.
  Future<String?> toggleLike(String videoId, {bool onlyIfUnliked = false}) async {
    final idx = state.posts.indexWhere((p) => p.id == videoId);
    final VideoPost? previous = idx >= 0 ? state.posts[idx] : null;
    if (previous != null) {
      if (onlyIfUnliked && previous.isLiked) return null;
      final nextLiked = !previous.isLiked;
      final nextCount = (previous.likes + (nextLiked ? 1 : -1)).clamp(0, 1 << 30);
      _replacePost(previous.copyWith(isLiked: nextLiked, likes: nextCount));
    }
    _localChanges++;

    try {
      final token = await _resolveToken();
      final res = await _repo.toggleLike(videoId, token: token);
      final isLiked = res['isLiked'] == true || res['liked'] == true;
      final likesCount = (res['likesCount'] as num?)?.toInt();
      if (mounted) {
        final curIdx = state.posts.indexWhere((p) => p.id == videoId);
        if (curIdx >= 0) {
          final cur = state.posts[curIdx];
          _replacePost(
            cur.copyWith(
              isLiked: isLiked,
              likes: likesCount ?? cur.likes,
            ),
          );
        }
      }
      return null;
    } catch (e) {
      if (mounted && previous != null) {
        _replacePost(previous);
      }
      return formatError(e);
    } finally {
      _localChanges++;
    }
  }

  Future<void> recordView(String videoId) async {
    final newViews = await _repo.recordView(videoId);
    if (!mounted || newViews == null) return;
    final idx = state.posts.indexWhere((p) => p.id == videoId);
    if (idx >= 0) {
      _replacePost(state.posts[idx].copyWith(views: newViews));
    }
  }

  void applyLikeUpdate(String videoId, {required bool isLiked, required int likes}) {
    _localChanges++;
    final idx = state.posts.indexWhere((p) => p.id == videoId);
    if (idx >= 0) {
      _replacePost(state.posts[idx].copyWith(isLiked: isLiked, likes: likes));
    }
  }

  void adjustCommentsCount(String videoId, int delta) {
    final idx = state.posts.indexWhere((p) => p.id == videoId);
    if (idx >= 0) {
      final cur = state.posts[idx];
      final nextCount = (cur.commentsCount + delta).clamp(0, 1 << 30);
      _replacePost(cur.copyWith(commentsCount: nextCount));
    }
  }

  void setCommentsCount(String videoId, int count) {
    final idx = state.posts.indexWhere((p) => p.id == videoId);
    if (idx >= 0 && state.posts[idx].commentsCount != count) {
      _replacePost(state.posts[idx].copyWith(commentsCount: count));
    }
  }

  void updateAuthorFollowStatus(String authorId, bool isFollowing) {
    if (authorId.isEmpty) return;
    state = state.copyWith(
      posts: [
        for (final p in state.posts)
          if (p.authorId == authorId) p.copyWith(isFollowingAuthor: isFollowing) else p,
      ],
    );
  }

  void _replacePost(VideoPost updated) {
    state = state.copyWith(
      posts: [
        for (final p in state.posts)
          if (p.id == updated.id) updated else p,
      ],
    );
  }

  /// Converts [video] to a phone-friendly MP4, uploads it with metadata to POST /api/videos,
  /// and inserts it at the top of the feed.
  Future<VideoPost> upload(
    File video, {
    File? thumbnail,
    Uint8List? videoBytes,
    Uint8List? thumbnailBytes,
    String caption = '',
    String category = 'Entertainment',
    String audience = 'Public',
    bool allowComments = true,
    bool allowDownloads = true,
    bool allowShare = true,
    String? location,
    String? musicTitle,
    String? snapLensName,
    List<String> taggedUsernames = const [],
    void Function(UploadStep step, double progress)? onProgress,
  }) async {
    final playable = kIsWeb
        ? video
        : await VideoProcessor.makePlayable(
            video.path,
            onProgress: (p) => onProgress?.call(UploadStep.converting, p),
          );
    if (!kIsWeb) {
      if (await playable.length() > ApiConfig.maxServerVideoBytes) {
        throw const HttpException(
          'This video is still over 500 MB after compression. Please choose a shorter one.',
        );
      }
      thumbnail ??= await VideoProcessor.thumbnail(playable.path);
    }
    final authState = _ref.read(authControllerProvider);
    final profile = _ref.read(profileControllerProvider).profile;
    final currentUser = authState.currentUser;
    final token = await _resolveToken();

    final id = (currentUser != null && currentUser.id.isNotEmpty)
        ? currentUser.id
        : (profile.id.isNotEmpty ? profile.id : (await _resolveMyId() ?? ''));
    final name = (currentUser != null && currentUser.name.isNotEmpty)
        ? currentUser.name
        : (profile.name.isNotEmpty ? profile.name : 'Creator');
    final username = (currentUser != null && currentUser.username.isNotEmpty)
        ? currentUser.username
        : (profile.username.isNotEmpty ? profile.username : 'creator');
    final avatar = (currentUser != null && currentUser.avatarUrl.isNotEmpty)
        ? currentUser.avatarUrl
        : profile.avatarUrl;

    final post = await _repo.uploadVideo(
      video: playable,
      thumbnail: thumbnail,
      videoBytes: videoBytes,
      thumbnailBytes: thumbnailBytes,
      token: token,
      caption: caption,
      category: category,
      audience: audience,
      allowComments: allowComments,
      allowDownloads: allowDownloads,
      allowShare: allowShare,
      location: location,
      musicTitle: musicTitle,
      snapLensName: snapLensName,
      taggedUsernames: taggedUsernames,
      onProgress: (p) => onProgress?.call(UploadStep.uploading, p),
      author: PostAuthor(
        id: id,
        name: name,
        username: username,
        avatar: avatar.startsWith('http') ? avatar : '',
      ),
    );
    try {
      await _ref.read(profileControllerProvider.notifier).fetchMyProfile(token: token);
    } catch (_) {}
    if (mounted) {
      _localChanges++;
      state = state.copyWith(
        myId: id,
        posts: [post, ...state.posts.where((p) => p.id != post.id)],
      );
    }
    return post;
  }

  Future<void> delete(VideoPost post) async {
    final token = await _resolveToken();
    await _repo.deletePost(post, token: token);
    if (mounted) {
      _localChanges++;
      state = state.copyWith(
        posts: state.posts.where((p) => p.id != post.id).toList(),
      );
    }
    try {
      await _ref.read(profileControllerProvider.notifier).fetchMyProfile(token: token);
    } catch (_) {}
  }
}

final postsRepositoryProvider = Provider<PostsRepository>(
  (ref) => PostsRepository.create(
    refreshToken: () async {
      final refreshed = await ref.read(authControllerProvider.notifier).refreshAccessToken();
      return refreshed ? ref.read(authControllerProvider).accessToken : null;
    },
  ),
);

final postsControllerProvider = StateNotifierProvider<PostsController, PostsState>((ref) {
  final controller = PostsController(ref, ref.watch(postsRepositoryProvider));
  ref.listen<AuthState>(authControllerProvider, (prev, next) {
    final prevUser = prev?.currentUser?.id;
    final nextUser = next.currentUser?.id;
    final prevToken = prev?.accessToken;
    final nextToken = next.accessToken;
    if (prevUser != nextUser || prevToken != nextToken) {
      controller.refresh();
    }
  });
  return controller;
});
