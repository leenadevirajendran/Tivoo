import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/core/config/api_config.dart';
import 'package:tivoo/core/utils/server_time.dart';
import 'package:tivoo/features/explore/data/posts_repository.dart';
import 'package:tivoo/features/explore/data/remote_posts_repository.dart';
import 'package:tivoo/features/explore/domain/models/post_comment.dart';
import 'package:tivoo/features/explore/domain/models/video_post.dart';
import 'package:tivoo/features/explore/presentation/controllers/comments_controller.dart';
import 'package:tivoo/features/explore/presentation/controllers/posts_controller.dart';

const _base = 'http://api.test';

Map<String, dynamic> _videoJson(String id, {int likes = 0}) => {
  'id': id,
  'authorId': 'u1',
  'authorName': 'Maya',
  'authorUsername': 'maya',
  'videoUrl': '/media/$id.mp4',
  'createdAt': '2026-12-17T09:00:00',
  'likes': likes,
};

PostComment _comment(String id, {String? parent, int minute = 0}) => PostComment(
  id: id,
  authorName: 'a',
  authorAvatar: '',
  text: id,
  createdAt: DateTime(2026, 12, 17, 10, minute),
  parentCommentId: parent,
);

class _Repo implements PostsRepository {
  List<VideoPost> feed = [];
  List<PostComment> comments = [];
  Completer<List<PostComment>>? heldFetch;
  Completer<PostComment>? heldAdd;

  @override
  Future<List<VideoPost>> fetchFeed({
    String feedType = 'for_you',
    int page = 1,
    int pageSize = 20,
    String? category,
    String? query,
    String? token,
    String? seed,
  }) async => List.of(feed);

  @override
  Future<VideoPost> fetchVideo(String videoId, {String? token}) async =>
      feed.firstWhere((p) => p.id == videoId);

  @override
  Future<List<PostComment>> fetchComments(
    String videoId, {
    String? token,
    String? currentUserId,
  }) => heldFetch?.future ?? Future.value(List.of(comments));

  @override
  Future<PostComment> addComment(
    String videoId,
    String text, {
    String? parentCommentId,
    String? token,
    String? currentUserId,
  }) => heldAdd!.future;

  @override
  Future<void> deleteComment(String commentId, {String? token}) async {}

  @override
  Future<String> deviceId() async => 'device';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'tivoo_access_token': 'old'});
  });

  test('zone-less server timestamps are read as UTC', () {
    final expected = DateTime.utc(2026, 12, 17, 9);
    expect(parseServerTime('2026-12-17T09:00:00')!.isAtSameMomentAs(expected), isTrue);
    expect(parseServerTime('2026-12-17T09:00:00Z')!.isAtSameMomentAs(expected), isTrue);
    expect(parseServerTime('2026-12-17T14:30:00+05:30')!.isAtSameMomentAs(expected), isTrue);
    expect(parseServerTime(null), isNull);
  });

  group('RemotePostsRepository', () {
    test('the whole app talks to the VPS only, over HTTPS', () {
      expect(ApiConfig.baseUrl, 'https://api.tivoo.in');
      expect(ApiConfig.wsBaseUrl, 'wss://api.tivoo.in');
      expect((PostsRepository.create() as RemotePostsRepository).baseUrl, ApiConfig.baseUrl);
    });

    test('old plain-HTTP links to the server move to HTTPS', () {
      expect(ApiConfig.resolveMediaUrl('http://72.62.66.99/media/a.jpg'), 'https://api.tivoo.in/media/a.jpg');
      expect(ApiConfig.resolveMediaUrl('http://api.tivoo.in/media/b.mp4'), 'https://api.tivoo.in/media/b.mp4');
      expect(ApiConfig.resolveMediaUrl('/media/c.jpg'), 'https://api.tivoo.in/media/c.jpg');
      // Other sites, and look-alike hosts, are left alone.
      expect(ApiConfig.resolveMediaUrl('http://cdn.example/d.jpg'), 'http://cdn.example/d.jpg');
      expect(ApiConfig.resolveMediaUrl('http://72.62.66.990/e.jpg'), 'http://72.62.66.990/e.jpg');
    });

    test('an expired token is refreshed once and the comment is still posted', () async {
      final tokens = <String?>[];
      final repo = RemotePostsRepository(
        _base,
        client: MockClient((req) async {
          tokens.add(req.headers['Authorization']);
          if (req.headers['Authorization'] != 'Bearer new') {
            return http.Response('{"error":"Token has expired"}', 401);
          }
          return http.Response(jsonEncode({'id': 'c1', 'text': 'hi'}), 201);
        }),
        refreshToken: () async => 'new',
      );
      expect((await repo.addComment('v1', 'hi', token: 'old')).id, 'c1');
      expect(tokens, ['Bearer old', 'Bearer new']);
    });

    test('comments still load for an account whose session cannot be refreshed', () async {
      final repo = RemotePostsRepository(
        _base,
        client: MockClient(
          (req) async => req.headers.containsKey('Authorization')
              ? http.Response('{"error":"Invalid"}', 401)
              : http.Response('{"comments":[{"id":"c1","text":"hi"}],"total":1}', 200),
        ),
        refreshToken: () async => null,
      );
      expect(await repo.fetchComments('v1', token: 'old'), hasLength(1));
    });

    test('upload sends the whole file over a real connection and reports progress', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final dir = await Directory.systemTemp.createTemp('tivoo_upload_test');
      addTearDown(() => dir.delete(recursive: true));
      final video = File('${dir.path}/clip.mp4');
      await video.writeAsBytes(List.filled(3 * 1024 * 1024, 7));

      var received = 0;
      int? declared;
      server.listen((req) async {
        declared = req.contentLength;
        await for (final chunk in req) {
          received += chunk.length;
        }
        req.response.statusCode = 201;
        req.response.write(jsonEncode(_videoJson('v9')));
        await req.response.close();
      });

      // flutter_test stubs HttpClient; run the request with the real one.
      final post = await HttpOverrides.runWithHttpOverrides(() async {
        final progress = <double>[];
        final repo = RemotePostsRepository('http://127.0.0.1:${server.port}');
        final result = await repo.uploadVideo(
          video: video,
          token: 't',
          author: const PostAuthor(id: 'u', name: 'n', username: 'n', avatar: ''),
          onProgress: progress.add,
        );
        expect(progress.length, greaterThan(5));
        expect(progress, orderedEquals([...progress]..sort()));
        expect(progress.last, 1);
        return result;
      }, _RealHttp());

      expect(post.id, 'v9');
      expect(received, declared);
      expect(received, greaterThan(3 * 1024 * 1024));
    });

    test('a 413 from the proxy gives a readable message', () async {
      final repo = RemotePostsRepository(
        _base,
        client: MockClient((_) async => http.Response('<html>413</html>', 413)),
      );
      await expectLater(
        repo.toggleLike('v1', token: 't'),
        throwsA(predicate((e) => e.toString().contains('too large'))),
      );
    });
  });

  test('background sync keeps reel order, updates counts and only counts new reels', () async {
    VideoPost post(String id, {int likes = 0}) => VideoPost.fromJson(_videoJson(id, likes: likes));
    final repo = _Repo()..feed = [post('a'), post('b'), post('c')];
    final container = ProviderContainer(
      overrides: [postsRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    final controller = container.read(postsControllerProvider.notifier);
    await pumpEventQueue(); // Let the saved session restore, which reloads the feed.
    await controller.refresh();

    repo.feed = [post('new'), post('c'), post('a', likes: 5)];
    await controller.refresh(silent: true);

    // The reel being watched never jumps: new reels wait behind the "New reels" button.
    final synced = container.read(postsControllerProvider);
    expect(synced.posts.map((p) => p.id), ['a', 'b', 'c']);
    expect(synced.posts.first.likes, 5);
    expect(synced.newReelsCount, 1);

    await controller.refresh();
    final refreshed = container.read(postsControllerProvider);
    expect(refreshed.posts.map((p) => p.id), ['new', 'c', 'a']);
    expect(refreshed.newReelsCount, 0);
  });

  group('comments', () {
    test('replies are listed under their parent, oldest first', () {
      final ordered = threadComments([
        _comment('r2', parent: 'r1', minute: 4),
        _comment('root2', minute: 3),
        _comment('r1', parent: 'root1', minute: 2),
        _comment('orphan', parent: 'gone', minute: 1),
        _comment('root1'),
      ]);
      expect(ordered.map((c) => c.id), ['root2', 'orphan', 'root1', 'r1', 'r2']);
    });

    test('a poll overlapping a new comment neither hides nor duplicates it', () async {
      final repo = _Repo()..comments = [_comment('c1')];
      final container = ProviderContainer(
        overrides: [postsRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      final provider = commentsProvider(('v1', false));
      final controller = container.read(provider.notifier);
      await controller.loadRealComments();

      repo.heldAdd = Completer();
      repo.heldFetch = Completer();
      final poll = controller.loadRealComments(silent: true);
      final add = controller.add('hello');
      await pumpEventQueue();
      repo.heldFetch!.complete([_comment('c2'), _comment('c1')]);
      await poll;
      expect(container.read(provider).comments, hasLength(2));

      repo.heldAdd!.complete(_comment('c2'));
      expect(await add, isNull);
      expect(container.read(provider).comments.map((c) => c.id), ['c2', 'c1']);
    });

    test('deleting a comment removes its replies', () async {
      final repo = _Repo()
        ..comments = [_comment('r', parent: 'root'), _comment('other'), _comment('root')];
      final container = ProviderContainer(
        overrides: [postsRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      final provider = commentsProvider(('v1', false));
      final controller = container.read(provider.notifier);
      await controller.loadRealComments();
      await controller.delete('root');
      expect(container.read(provider).comments.map((c) => c.id), ['other']);
    });
  });
}

class _RealHttp extends HttpOverrides {}
