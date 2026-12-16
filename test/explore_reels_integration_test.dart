import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/features/explore/data/posts_repository.dart';
import 'package:tivoo/features/explore/domain/models/post_comment.dart';
import 'package:tivoo/features/explore/domain/models/video_post.dart';
import 'package:tivoo/features/explore/presentation/controllers/explore_controller.dart';
import 'package:tivoo/features/explore/presentation/controllers/posts_controller.dart';
import 'package:tivoo/features/explore/presentation/screens/explore_screen.dart';

class _FeedTestRepository implements PostsRepository {
  bool shouldFail = false;
  bool shouldFailLike = false;
  List<VideoPost> forYouPosts;
  List<VideoPost> followingPosts;
  final List<String> recordedViews = [];

  _FeedTestRepository({
    List<VideoPost>? forYouPosts,
    List<VideoPost>? followingPosts,
  })  : forYouPosts = forYouPosts ??
            [
              VideoPost(
                id: 'vid_1',
                authorId: 'auth_1',
                authorName: 'Maya',
                authorUsername: 'maya_live',
                authorAvatar: '',
                videoUrl: '',
                hlsUrl: 'https://cdn.tivoo.app/hls/vid_1/master.m3u8',
                caption: 'Dance night #music',
                category: 'Dance',
                hashtags: ['music'],
                transcodingStatus: 'ready',
                createdAt: DateTime(2026, 12, 16),
                likes: 4,
                views: 25,
                commentsCount: 2,
                isLiked: false,
                isFollowingAuthor: false,
              ),
            ],
        followingPosts = followingPosts ?? const [];

  @override
  Future<List<VideoPost>> fetchFeed({
    String feedType = 'for_you',
    int page = 1,
    int pageSize = 20,
    String? category,
    String? query,
    String? token,
  }) async {
    if (shouldFail) {
      throw const HttpException('Network unreachable');
    }
    final source = feedType == 'following' ? followingPosts : forYouPosts;
    if (page > 1) return const [];
    if (query == null || query.isEmpty) return List.of(source);
    final q = query.toLowerCase();
    return source
        .where((p) =>
            p.caption.toLowerCase().contains(q) ||
            p.authorName.toLowerCase().contains(q))
        .toList();
  }

  @override
  Future<Map<String, dynamic>> toggleLike(String videoId, {String? token}) async {
    if (shouldFailLike) {
      throw const HttpException('Please log in again');
    }
    final p = forYouPosts.firstWhere((e) => e.id == videoId);
    final nextLiked = !p.isLiked;
    final nextLikes = p.likes + (nextLiked ? 1 : -1);
    return {'likesCount': nextLikes, 'isLiked': nextLiked};
  }

  @override
  Future<int?> recordView(String videoId) async {
    recordedViews.add(videoId);
    return 26;
  }

  @override
  Future<void> deletePost(VideoPost post, {String? token}) async {}

  @override
  Future<List<PostComment>> fetchComments(
    String videoId, {
    String? token,
    String? currentUserId,
  }) async => const [];

  @override
  Future<PostComment> addComment(
    String videoId,
    String text, {
    String? parentCommentId,
    String? token,
    String? currentUserId,
  }) => throw UnimplementedError();

  @override
  Future<Map<String, dynamic>> toggleCommentLike(String commentId, {String? token}) =>
      throw UnimplementedError();

  @override
  Future<void> deleteComment(String commentId, {String? token}) =>
      throw UnimplementedError();

  @override
  Future<String> deviceId() async => 'device_test';

  @override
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
    String? snapLensName,
    void Function(double progress)? onProgress,
  }) => throw UnimplementedError();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'tivoo_access_token': 'test_jwt_token'});
  });

  group('Model JSON contracts', () {
    test('VideoPost.fromJson parses metadata and prefers ready HLS playbackUrl', () {
      final post = VideoPost.fromJson({
        'id': 'v100',
        'authorId': 'u42',
        'authorName': 'Sangeetha',
        'authorUsername': 'sangee',
        'authorAvatar': '',
        'authorVerified': true,
        'videoUrl': 'https://api.tivoo.app/storage/videos/raw.mp4',
        'hlsUrl': 'https://api.tivoo.app/storage/videos/hls/v100/master.m3u8',
        'transcodingStatus': 'ready',
        'caption': 'Sunset #gold',
        'category': 'Dance',
        'hashtags': ['gold'],
        'audience': 'Followers',
        'allowComments': false,
        'allowDownloads': false,
        'allowShare': false,
        'location': 'Chennai',
        'musicTitle': 'Midnight',
        'snapLensName': 'Neon Glow',
        'likes': 19,
        'views': 1500,
        'commentsCount': 7,
        'sharesCount': 3,
        'isLiked': true,
        'isFollowingAuthor': true,
        'createdAt': '2026-12-16T08:00:00Z',
      });

      expect(post.playbackUrl, 'https://api.tivoo.app/storage/videos/hls/v100/master.m3u8');
      expect(post.isLiked, isTrue);
      expect(post.isFollowingAuthor, isTrue);
      expect(post.allowComments, isFalse);
      expect(post.allowShare, isFalse);
      expect(post.location, 'Chennai');
      expect(post.musicTitle, 'Midnight');
      expect(post.snapLensName, 'Neon Glow');
      expect(post.commentsCount, 7);
      expect(post.formattedViews, '1.5K');

      final pending = post.copyWith(transcodingStatus: 'processing');
      expect(pending.playbackUrl, 'https://api.tivoo.app/storage/videos/raw.mp4');
    });

    test('PostComment.fromJson parses likes, isLiked, isMine, parentCommentId and resolves relative avatar', () {
      final comment = PostComment.fromJson(
        {
          'id': 'c55',
          'userId': 'u10',
          'authorUsername': 'leena',
          'authorName': 'Leena',
          'authorAvatar': '/storage/avatars/u10.jpg',
          'text': 'Love this!',
          'likes': 4,
          'isLiked': true,
          'parentCommentId': 'c50',
          'createdAt': '2026-12-16T09:00:00Z',
        },
        currentUserId: 'u10',
        baseUrl: 'http://72.62.66.99',
      );

      expect(comment.likes, 4);
      expect(comment.isLiked, isTrue);
      expect(comment.isMine, isTrue);
      expect(comment.parentCommentId, 'c50');
      expect(comment.authorAvatar, 'http://72.62.66.99/storage/avatars/u10.jpg');
    });
  });

  group('PostsController feed & interactions', () {
    test('switchFeed("following") returns empty list cleanly without fallback and toggleLike rolls back on failure', () async {
      final repo = _FeedTestRepository();
      final container = ProviderContainer(
        overrides: [postsRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      await container.read(postsControllerProvider.notifier).refresh();
      expect(container.read(postsControllerProvider).posts.length, 1);

      // Optimistic like + server confirm
      final err = await container.read(postsControllerProvider.notifier).toggleLike('vid_1');
      expect(err, isNull);
      expect(container.read(postsControllerProvider).posts.first.isLiked, isTrue);
      expect(container.read(postsControllerProvider).posts.first.likes, 5);

      // Rollback on failure
      repo.shouldFailLike = true;
      final errFail = await container.read(postsControllerProvider.notifier).toggleLike('vid_1');
      expect(errFail, 'Please log in again');
      expect(container.read(postsControllerProvider).posts.first.isLiked, isTrue);
      expect(container.read(postsControllerProvider).posts.first.likes, 5);

      // Following feed empty stays empty (no fallback to for_you)
      await container.read(postsControllerProvider.notifier).switchFeed('following');
      expect(container.read(postsControllerProvider).activeFeedType, 'following');
      expect(container.read(postsControllerProvider).posts, isEmpty);
    });

    test('exploreStreamsProvider maps real VideoPost playbackUrl and isFollowingAuthor', () async {
      final repo = _FeedTestRepository();
      final container = ProviderContainer(
        overrides: [postsRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      await container.read(postsControllerProvider.notifier).refresh();
      final streams = container.read(exploreStreamsProvider);
      expect(streams.length, 1);
      expect(streams.first.videoAssetPath, 'https://cdn.tivoo.app/hls/vid_1/master.m3u8');
      expect(streams.first.commentsCount, 2);

      container.read(exploreSearchProvider.notifier).state = 'nonexistent';
      expect(container.read(exploreStreamsProvider), isEmpty);
    });
  });

  group('ExploreScreen UI states', () {
    testWidgets('shows error state with Retry button on failure and loads reels on Retry', (tester) async {
      final repo = _FeedTestRepository()..shouldFail = true;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [postsRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(home: ExploreScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Could not load reels'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      repo.shouldFail = false;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Following'), findsOneWidget);
      expect(find.text('For You'), findsOneWidget);
      expect(find.text('Maya'), findsOneWidget);
      expect(repo.recordedViews, contains('vid_1'));
    });

    testWidgets('switching to Following empty state shows Browse For You CTA', (tester) async {
      final repo = _FeedTestRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [postsRepositoryProvider.overrideWithValue(repo)],
          child: const MaterialApp(home: ExploreScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('Following'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Nothing in Following yet'), findsOneWidget);
      expect(find.text('Browse For You'), findsOneWidget);

      await tester.tap(find.text('Browse For You'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Maya'), findsOneWidget);
    });
  });
}
