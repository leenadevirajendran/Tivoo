import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:tivoo/core/config/api_config.dart';
import 'package:tivoo/core/services/session_storage.dart';
import 'package:tivoo/features/auth/presentation/controllers/auth_controller.dart';
import 'package:tivoo/features/profile/presentation/controllers/profile_controller.dart';
import 'package:tivoo/features/explore/data/posts_repository.dart';
import 'package:tivoo/features/explore/data/video_processor.dart';
import 'package:tivoo/features/explore/domain/models/video_post.dart';
import 'package:tivoo/features/video_creator/domain/models/reel_edits.dart';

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

  /// Reels found by a background sync that aren't on screen yet. Shown as a "New reels" button;
  /// they appear at the top on the next refresh, so the playing reel never jumps.
  final int newReelsCount;

  const PostsState({
    this.posts = const [],
    this.myId,
    this.activeFeedType = 'for_you',
    this.page = 1,
    this.hasMore = true,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.loadError,
    this.newReelsCount = 0,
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
    int? newReelsCount,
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
      newReelsCount: newReelsCount ?? this.newReelsCount,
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

  /// Mixes the For You order. A full refresh picks a new one; paging and background syncs reuse it
  /// so the server returns the same order and no reel is skipped or shown twice.
  String _seed = _newSeed();

  static final Random _random = Random();

  /// Reels the user marked "Not interested" during this session.
  final Set<String> _hiddenIds = <String>{};

  List<VideoPost> _visible(Iterable<VideoPost> posts) =>
      [for (final p in posts) if (!_hiddenIds.contains(p.id)) p];

  static String _newSeed() => _random.nextInt(1 << 31).toRadixString(36);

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

  /// Reloads the feed in a freshly mixed order, newest reels first.
  ///
  /// With [silent], posts already on screen keep their place and only their counts change; reels
  /// that weren't there before are counted in [PostsState.newReelsCount] instead of being inserted,
  /// so the reel being watched never jumps.
  Future<void> refresh({String? feedType, String? query, bool silent = false}) async {
    final targetFeed = feedType ?? state.activeFeedType;
    final merge = silent && state.posts.isNotEmpty && targetFeed == state.activeFeedType;
    if (!merge) {
      _generation++;
      _seed = _newSeed();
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
        seed: _seed,
      );
      if (!mounted || generation != _generation) return;
      if (merge) {
        if (localChanges != _localChanges) return;
        final fresh = {for (final p in _visible(posts)) p.id: p};
        final updated = [for (final p in state.posts) fresh.remove(p.id) ?? p];
        final unseen = fresh.values.where((p) => p.authorId != myId).length;
        state = state.copyWith(
          posts: updated,
          myId: myId,
          clearError: true,
          newReelsCount: unseen,
        );
        return;
      }
      state = state.copyWith(
        posts: _visible(posts),
        myId: myId,
        activeFeedType: targetFeed,
        page: 1,
        hasMore: posts.length >= _pageSize,
        isLoading: false,
        isLoadingMore: false,
        clearError: true,
        newReelsCount: 0,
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

  /// A reel by id: from the loaded feed when possible, otherwise from the server.
  Future<VideoPost> findVideo(String videoId) async {
    for (final p in state.posts) {
      if (p.id == videoId) return p;
    }
    return _repo.fetchVideo(videoId, token: await _resolveToken());
  }

  /// Puts a reel the user just posted some other way (for example a saved live)
  /// at the top of the list, so it shows on their profile right away.
  Future<void> addMyPost(String videoId) async {
    if (videoId.isEmpty) return;
    final post = await _repo.fetchVideo(videoId, token: await _resolveToken());
    final myId = await _resolveMyId();
    if (!mounted) return;
    _localChanges++;
    state = state.copyWith(
      myId: myId,
      posts: [post, ...state.posts.where((p) => p.id != post.id)],
    );
  }

  /// Hides one reel from this feed for the rest of the session ("Not interested").
  void hidePost(String videoId) {
    _hiddenIds.add(videoId);
    _localChanges++;
    state = state.copyWith(
      posts: [for (final p in state.posts) if (p.id != videoId) p],
    );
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
        seed: _seed,
      );
      if (!mounted || generation != _generation) return;
      final existingIds = state.posts.map((p) => p.id).toSet();
      final appended = _visible(more).where((p) => !existingIds.contains(p.id)).toList();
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
    String? musicId,
    double? musicVolume,
    double? originalVolume,
    String? snapLensName,
    List<String> taggedUsernames = const [],
    void Function(UploadStep step, double progress)? onProgress,
    ReelEdits? edits,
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
      musicId: musicId,
      musicVolume: musicVolume,
      originalVolume: originalVolume,
      snapLensName: snapLensName,
      taggedUsernames: taggedUsernames,
      edits: edits,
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
