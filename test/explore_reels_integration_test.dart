import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/features/video_creator/domain/models/reel_edits.dart';
import 'package:tivoo/features/activity/domain/models/activity_item_model.dart';
import 'package:tivoo/features/activity/presentation/controllers/activity_controller.dart';
import 'package:tivoo/features/explore/data/posts_repository.dart';
import 'package:tivoo/features/explore/domain/models/post_comment.dart';
import 'package:tivoo/features/explore/domain/models/video_post.dart';
import 'package:tivoo/features/explore/presentation/controllers/explore_controller.dart';
import 'package:tivoo/features/explore/presentation/controllers/posts_controller.dart';
import 'package:tivoo/features/explore/presentation/screens/explore_screen.dart';
import 'package:tivoo/features/explore/presentation/screens/video_post_viewer_screen.dart';
import 'package:tivoo/features/messages/presentation/controllers/messages_controller.dart';
import 'package:tivoo/features/video_creator/presentation/widgets/cover_picker_dialog.dart';

/// The Messages button on Reels needs a messages controller; this one never goes online.
final _offlineMessages = messagesControllerProvider.overrideWith(
  (ref) => MessagesController(null, MockClient((_) async => http.Response('{}', 200))),
);

class _FeedTestRepository implements PostsRepository {
  bool shouldFail = false;
  bool shouldFailLike = false;
  List<VideoPost> forYouPosts;
  final List<String> recordedViews = [];
  final List<String?> seeds = [];

  _FeedTestRepository({List<VideoPost>? forYouPosts})
      : forYouPosts = forYouPosts ??
            [
              VideoPost(
                id: 'vid_1',
                authorId: 'auth_1',
                authorName: 'Maya',
                authorUsername: 'maya_live',
                authorAvatar: '',
                videoUrl: 'https://cdn.tivoo.app/videos/vid_1/video.mp4',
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
            ];

  @override
  Future<List<VideoPost>> fetchFeed({
    String feedType = 'for_you',
    int page = 1,
    int pageSize = 20,
    String? category,
    String? query,
    String? token,
    String? seed,
  }) async {
    seeds.add(seed);
    if (shouldFail) {
      throw const HttpException('Network unreachable');
    }
    if (page > 1) return const [];
    if (query == null || query.isEmpty) return List.of(forYouPosts);
    final q = query.toLowerCase();
    return forYouPosts
        .where((p) =>
            p.caption.toLowerCase().contains(q) ||
            p.authorName.toLowerCase().contains(q))
        .toList();
  }

  @override
  Future<VideoPost> fetchVideo(String videoId, {String? token}) async =>
      forYouPosts.firstWhere((p) => p.id == videoId);

  @override
  Future<Map<String, dynamic>> toggleLike(String videoId, {String? token}) async {
    if (shouldFailLike) {
      throw const HttpException('Please log in again');
    }
    final idx = forYouPosts.indexWhere((e) => e.id == videoId);
    final p = forYouPosts[idx];
    final nextLiked = !p.isLiked;
    final nextLikes = p.likes + (nextLiked ? 1 : -1);
    forYouPosts[idx] = p.copyWith(isLiked: nextLiked, likes: nextLikes);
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
    String? musicId,
    double? musicVolume,
    double? originalVolume,
    String? snapLensName,
    List<String> taggedUsernames = const [],
    void Function(double progress)? onProgress,
    ReelEdits? edits,
  }) => throw UnimplementedError();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'tivoo_access_token': 'test_jwt_token'});
  });

  group('Model JSON contracts', () {
    test('VideoPost.fromJson prefers progressive MP4 on Android and ready HLS on iOS', () {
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

      expect(post.isLiked, isTrue);
      expect(post.isFollowingAuthor, isTrue);
      expect(post.allowComments, isFalse);
      expect(post.allowShare, isFalse);
      expect(post.location, 'Chennai');
      expect(post.musicTitle, 'Midnight');
      expect(post.snapLensName, 'Neon Glow');
      expect(post.commentsCount, 7);
      expect(post.formattedViews, '1.5K');

      // On Android (default test target platform), progressive MP4 is primary for stability.
      expect(post.playbackUrl, 'https://api.tivoo.app/storage/videos/raw.mp4');

      // On iOS, ready HLS is primary and falls back to MP4 while processing.
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        expect(post.playbackUrl, 'https://api.tivoo.app/storage/videos/hls/v100/master.m3u8');
        final pending = post.copyWith(transcodingStatus: 'processing');
        expect(pending.playbackUrl, 'https://api.tivoo.app/storage/videos/raw.mp4');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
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
        baseUrl: 'https://api.tivoo.in',
      );

      expect(comment.likes, 4);
      expect(comment.isLiked, isTrue);
      expect(comment.isMine, isTrue);
      expect(comment.parentCommentId, 'c50');
      expect(comment.authorAvatar, 'https://api.tivoo.in/storage/avatars/u10.jpg');
    });
  });

  group('PostsController feed & interactions', () {
    test('toggleLike syncs server count, rolls back on error, and refresh picks up cross-account updates', () async {
      final repo = _FeedTestRepository();
      final container = ProviderContainer(
        overrides: [postsRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      await container.read(postsControllerProvider.notifier).refresh();
      expect(container.read(postsControllerProvider).posts.length, 1);

      // Account A likes -> count becomes 5
      final err = await container.read(postsControllerProvider.notifier).toggleLike('vid_1');
      expect(err, isNull);
      expect(container.read(postsControllerProvider).posts.first.isLiked, isTrue);
      expect(container.read(postsControllerProvider).posts.first.likes, 5);

      // Account B likes on another device -> simulated on server; refresh updates local state
      repo.forYouPosts[0] = repo.forYouPosts[0].copyWith(likes: 6, isLiked: false);
      await container.read(postsControllerProvider.notifier).refresh(silent: true);
      expect(container.read(postsControllerProvider).posts.first.likes, 6);

      // Rollback on failure
      repo.shouldFailLike = true;
      final errFail = await container.read(postsControllerProvider.notifier).toggleLike('vid_1');
      expect(errFail, 'Please log in again');
      expect(container.read(postsControllerProvider).posts.first.likes, 6);
    });

    test('exploreStreamsProvider maps platform playbackUrl + bidirectional fallback cleanly', () async {
      final repo = _FeedTestRepository();
      final container = ProviderContainer(
        overrides: [postsRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      await container.read(postsControllerProvider.notifier).refresh();
      final streamsAndroid = container.read(exploreStreamsProvider);
      expect(streamsAndroid.length, 1);
      expect(streamsAndroid.first.videoAssetPath, 'https://cdn.tivoo.app/videos/vid_1/video.mp4');
      expect(streamsAndroid.first.fallbackVideoUrl, 'https://cdn.tivoo.app/hls/vid_1/master.m3u8');
      expect(streamsAndroid.first.commentsCount, 2);

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        container.invalidate(exploreStreamsProvider);
        final streamsIos = container.read(exploreStreamsProvider);
        expect(streamsIos.first.videoAssetPath, 'https://cdn.tivoo.app/hls/vid_1/master.m3u8');
        expect(streamsIos.first.fallbackVideoUrl, 'https://cdn.tivoo.app/videos/vid_1/video.mp4');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }

      container.read(exploreSearchProvider.notifier).state = 'nonexistent';
      expect(container.read(exploreStreamsProvider), isEmpty);
    });

    test('ActivityController maps video_tag notifications into Mentions with videoId', () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/api/notifications');
        return http.Response(
          jsonEncode({
            'notifications': [
              {
                'id': 'n_tag_1',
                'notificationType': 'video_tag',
                'actorId': 'u_creator',
                'actorName': 'Leena Raj',
                'actorUsername': 'leenaraj',
                'actorAvatar': '',
                'title': 'tagged you in a reel',
                'body': '#Dance @krish_sakthi',
                'isRead': false,
                'createdAt': DateTime.now().toIso8601String(),
                'data': {'videoId': 'vid_tagged_99', 'userId': 'u_creator'},
              },
            ],
            'unreadCount': 1,
          }),
          200,
        );
      });

      final controller = ActivityController(null, client, false);
      await controller.fetchNotifications(token: 'jwt_test');

      expect(controller.state.unreadCount, 1);
      expect(controller.state.allActivities.length, 1);
      final item = controller.state.allActivities.first;
      expect(item.type, ActivityType.mention);
      expect(item.category, 'Mentions');
      expect(item.videoId, 'vid_tagged_99');
    });
  });

  group('ExploreScreen single feed UI states', () {
    testWidgets('shows single Reels screen without Following/For You tabs and recovers from error on Retry', (tester) async {
      final repo = _FeedTestRepository()..shouldFail = true;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [postsRepositoryProvider.overrideWithValue(repo), _offlineMessages],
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

      expect(find.text('Following'), findsNothing);
      expect(find.text('For You'), findsNothing);
      expect(find.text('Reels'), findsOneWidget);
      expect(find.text('Maya'), findsOneWidget);
      expect(repo.recordedViews, contains('vid_1'));
    });

    testWidgets('pulling down on the first reel reloads it in a new order', (tester) async {
      final repo = _FeedTestRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [postsRepositoryProvider.overrideWithValue(repo), _offlineMessages],
          child: const MaterialApp(home: ExploreScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('4'), findsOneWidget);
      expect(find.byTooltip('Refresh reels'), findsNothing);
      expect(find.byTooltip('Upload reel'), findsNothing);
      final seedsBefore = repo.seeds.whereType<String>().toSet();

      repo.forYouPosts[0] = repo.forYouPosts[0].copyWith(likes: 9);
      await tester.fling(find.byType(PageView), const Offset(0, 500), 1500);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('9'), findsOneWidget);
      expect(repo.seeds.last, isNotNull);
      expect(seedsBefore.contains(repo.seeds.last), isFalse);
    });

    testWidgets('Explore: ⋯ on others\' reels has only Copy link and Report; no follow, search or delete',
        (tester) async {
      final repo = _FeedTestRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [postsRepositoryProvider.overrideWithValue(repo), _offlineMessages],
          child: const MaterialApp(home: ExploreScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Maya'), findsOneWidget);
      expect(find.byIcon(Icons.search_rounded), findsNothing);
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      expect(find.text('Follow'), findsNothing);

      await tester.tap(find.byKey(const Key('reel_more_button')).first);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Copy link'), findsOneWidget);
      expect(find.text('Report'), findsOneWidget);
      expect(find.text('Delete reel'), findsNothing);
    });

    testWidgets('profile viewer: Delete is in the ⋯ menu of your own reel, behind a confirmation',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _FeedTestRepository();
      final mine = repo.forYouPosts[0].copyWith(authorId: 'device_test');
      repo.forYouPosts[0] = mine;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [postsRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(home: VideoPostViewerScreen(posts: [mine])),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      await tester.tap(find.bySemanticsLabel('More options'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Copy link'), findsOneWidget);
      await tester.tap(find.text('Delete reel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Delete this reel?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Delete this reel?'), findsNothing);
    });

    testWidgets('profile viewer: someone else\'s reel has no Delete', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _FeedTestRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [postsRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(home: VideoPostViewerScreen(posts: [repo.forYouPosts[0]])),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.bySemanticsLabel('More options'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Share to…'), findsOneWidget);
      expect(find.text('Delete reel'), findsNothing);
    });
  });

  group('CoverPickerDialog Instagram-style scrubber & gallery', () {
    testWidgets('loads video frames, scrubs timestamp, and saves selected frame as cover file', (tester) async {
      // Valid 1x1 transparent PNG bytes so Image.memory decodes cleanly in widget tests.
      final png1x1 = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=',
      );
      File? savedFile;
      Uint8List? savedBytes;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => CoverPickerDialog.show(
                  context,
                  videoPath: '/tmp/sample_reel.mp4',
                  videoDuration: const Duration(seconds: 7),
                  frameLoader: (_, _) async => png1x1,
                  onCoverSelected: (file, bytes, _) {
                    savedFile = file;
                    savedBytes = bytes;
                  },
                ),
                child: const Text('open_cover'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open_cover'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Edit Cover'), findsOneWidget);
      expect(find.text('Choose a frame from video'), findsOneWidget);
      expect(find.text('Add from Gallery'), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(savedFile, isNotNull);
      expect(savedBytes, isNotNull);
      if (savedFile != null && savedFile!.existsSync()) {
        savedFile!.deleteSync();
      }
    });
  });
}
