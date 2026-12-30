import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/features/video_creator/domain/models/reel_edits.dart';
import 'package:tivoo/features/explore/data/posts_repository.dart';
import 'package:tivoo/features/explore/domain/models/explore_stream_model.dart';
import 'package:tivoo/features/explore/domain/models/post_comment.dart';
import 'package:tivoo/features/explore/domain/models/video_post.dart';
import 'package:tivoo/features/explore/presentation/controllers/comments_controller.dart';
import 'package:tivoo/features/explore/presentation/controllers/explore_controller.dart';
import 'package:tivoo/features/explore/presentation/controllers/posts_controller.dart';
import 'package:tivoo/features/explore/presentation/widgets/comments_sheet.dart';
import 'package:tivoo/features/explore/presentation/widgets/explore_reel_card.dart';

class _FakePostsRepository implements PostsRepository {
  final Map<String, List<PostComment>> _commentsByVideo = {
    'video_1': [
      PostComment(
        id: 'c_1',
        authorName: 'Aarav',
        authorAvatar: '',
        text: 'Fire edit!',
        createdAt: DateTime(2026, 12, 16, 10, 0),
        likes: 2,
        isLiked: false,
        isMine: false,
      ),
    ],
    'video_empty': [],
  };

  final List<VideoPost> _feed = [
    VideoPost(
      id: 'video_1',
      authorId: 'author_99',
      authorName: 'Leena',
      authorUsername: 'leenaraj',
      authorAvatar: '',
      videoUrl: '',
      caption: 'Sunset vibes #tivoo',
      createdAt: DateTime(2026, 12, 16, 9, 0),
      likes: 10,
      commentsCount: 1,
    ),
  ];

  String? lastParentCommentId;
  bool deleteCalled = false;

  @override
  Future<List<VideoPost>> fetchFeed({
    String feedType = 'for_you',
    int page = 1,
    int pageSize = 20,
    String? category,
    String? query,
    String? token,
    String? seed,
  }) async => List.of(_feed);

  @override
  Future<List<PostComment>> fetchComments(
    String videoId, {
    String? token,
    String? currentUserId,
  }) async {
    return List.of(_commentsByVideo[videoId] ?? const []);
  }

  @override
  Future<PostComment> addComment(
    String videoId,
    String text, {
    String? parentCommentId,
    String? token,
    String? currentUserId,
  }) async {
    lastParentCommentId = parentCommentId;
    final created = PostComment(
      id: 'c_new_${DateTime.now().microsecondsSinceEpoch}',
      authorName: 'Leena',
      authorAvatar: '',
      text: text,
      createdAt: DateTime.now(),
      likes: 0,
      isLiked: false,
      isMine: true,
      parentCommentId: parentCommentId,
    );
    _commentsByVideo.putIfAbsent(videoId, () => []).insert(0, created);
    return created;
  }

  @override
  Future<Map<String, dynamic>> toggleCommentLike(
    String commentId, {
    String? token,
  }) async {
    for (final list in _commentsByVideo.values) {
      final idx = list.indexWhere((c) => c.id == commentId);
      if (idx >= 0) {
        final c = list[idx];
        final nextLiked = !c.isLiked;
        final nextLikes = (c.likes + (nextLiked ? 1 : -1)).clamp(0, 1 << 30);
        list[idx] = c.copyWith(isLiked: nextLiked, likes: nextLikes);
        return {'commentId': commentId, 'likes': nextLikes, 'isLiked': nextLiked};
      }
    }
    return {'commentId': commentId, 'likes': 1, 'isLiked': true};
  }

  @override
  Future<void> deleteComment(String commentId, {String? token}) async {
    deleteCalled = true;
    for (final list in _commentsByVideo.values) {
      // Like the backend, deleting a comment also deletes its replies.
      list.removeWhere((c) => c.id == commentId || c.parentCommentId == commentId);
    }
  }

  @override
  Future<VideoPost> fetchVideo(String videoId, {String? token}) async =>
      _feed.firstWhere((p) => p.id == videoId);

  @override
  Future<Map<String, dynamic>> toggleLike(String videoId, {String? token}) async =>
      {'likesCount': 11, 'isLiked': true};

  @override
  Future<int?> recordView(String videoId) async => 1;

  @override
  Future<void> deletePost(VideoPost post, {String? token}) async {}

  @override
  Future<String> deviceId() async => 'test_device';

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
  }) {
    throw UnimplementedError();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'tivoo_access_token': 'test_jwt_token'});
  });

  Future<void> openSheet(
    WidgetTester tester,
    _FakePostsRepository repo, {
    String itemId = 'video_1',
    bool allowComments = true,
    bool canModerateComments = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          postsRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => CommentsSheet.show(
                  context,
                  itemId: itemId,
                  allowComments: allowComments,
                  canModerateComments: canModerateComments,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('comments sheet loads server comments and displays reply action', (tester) async {
    final repo = _FakePostsRepository();
    await openSheet(tester, repo);

    expect(find.textContaining('Comments'), findsOneWidget);
    expect(find.text('Fire edit!'), findsOneWidget);
    expect(find.text('Reply'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping Comment on an ExploreReelCard opens the inline comments sheet', (tester) async {
    final repo = _FakePostsRepository();
    final post = (await repo.fetchFeed()).first;
    final ExploreStreamModel stream = postToExploreStream(post);

    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          postsRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          home: Scaffold(body: ExploreReelCard(stream: stream)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byIcon(Icons.chat_bubble_outline_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Fire edit!'), findsOneWidget);
    expect(find.text('Reply'), findsOneWidget);
  });

  testWidgets('posting a comment, replying, liking, and deleting syncs cleanly', (tester) async {
    final repo = _FakePostsRepository();
    await openSheet(tester, repo, itemId: 'video_empty');
    expect(find.text('No comments yet'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Nice video 🔥');
    await tester.pump();
    await tester.tap(find.byTooltip('Post'));
    await tester.pumpAndSettle();

    expect(find.text('Nice video 🔥'), findsOneWidget);
    expect(find.text('Leena'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
    expect(find.text('No comments yet'), findsNothing);

    // Like the posted comment -> count increments from 0 to 1
    await tester.tap(find.byIcon(Icons.favorite_border_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);

    // Reply passes parentCommentId
    await tester.tap(find.text('Reply').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Thanks!');
    await tester.pump();
    await tester.tap(find.byTooltip('Post'));
    await tester.pumpAndSettle();
    expect(repo.lastParentCommentId, isNotNull);
    expect(find.text('Thanks!'), findsOneWidget);

    // Delete comment (opens confirmation bottom sheet with 'Delete comment')
    await tester.tap(find.text('Delete').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete comment'));
    await tester.pumpAndSettle();
    expect(repo.deleteCalled, isTrue);
    expect(find.text('Thanks!'), findsNothing);
  });

  testWidgets('disables composer when allowComments is false', (tester) async {
    final repo = _FakePostsRepository();
    await openSheet(tester, repo, allowComments: false);

    expect(find.text('Comments are turned off for this reel.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('refreshes stale cached empty comments when CommentsSheet opens', (tester) async {
    final repo = _FakePostsRepository();
    final container = ProviderContainer(
      overrides: [postsRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    // Pre-cache empty comments list (simulating another account commenting later).
    await container
        .read(commentsProvider(('video_empty', true)).notifier)
        .loadRealComments();
    expect(
      container.read(commentsProvider(('video_empty', true))).comments,
      isEmpty,
    );

    // Simulate second phone adding a comment on the server.
    repo._commentsByVideo['video_empty'] = [
      PostComment(
        id: 'c_remote_1',
        authorName: 'Parveen',
        authorAvatar: '',
        text: 'Fresh comment from other phone!',
        createdAt: DateTime(2026, 12, 17, 11, 0),
        likes: 0,
        isLiked: false,
        isMine: false,
      ),
    ];

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => CommentsSheet.show(
                  context,
                  itemId: 'video_empty',
                  allowComments: true,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Fresh comment from other phone!'), findsOneWidget);
    expect(find.text('No comments yet'), findsNothing);
  });
}
