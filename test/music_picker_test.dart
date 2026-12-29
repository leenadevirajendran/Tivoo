import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tivoo/features/explore/data/remote_posts_repository.dart';
import 'package:tivoo/features/explore/domain/models/video_post.dart';
import 'package:tivoo/features/video_creator/domain/models/music_track.dart';
import 'package:tivoo/features/video_creator/domain/models/video_creation_state.dart';
import 'package:tivoo/features/video_creator/presentation/widgets/music_picker_sheet.dart';

Map<String, dynamic> _json(String id, String title, String mood, {double seconds = 155}) => {
      'id': id,
      'title': title,
      'artist': 'Kevin MacLeod',
      'mood': mood,
      'durationSeconds': seconds,
      'url': 'https://api.tivoo.in/media/music/$id.m4a',
      'credit': '"$title" Kevin MacLeod (incompetech.com), CC BY 4.0',
      'licenseUrl': 'https://creativecommons.org/licenses/by/4.0/',
    };

MusicTrack _track(String id, String title, String mood) => MusicTrack.fromJson(_json(id, title, mood));

void main() {
  group('MusicTrack', () {
    test('reads the server list and its moods', () {
      final list = MusicList.fromJson({
        'items': [
          _json('a1', 'Pixelland', 'Happy', seconds: 95.4),
          {'id': '', 'title': 'broken'},
        ],
        'moods': ['Happy', 'Indian'],
      });
      expect(list.items, hasLength(1)); // rows without an id or address are dropped
      final t = list.items.single;
      expect(t.displayTitle, 'Pixelland – Kevin MacLeod');
      expect(t.durationLabel, '1:35');
      expect(t.url, 'https://api.tivoo.in/media/music/a1.m4a');
      expect(list.moods, ['Happy', 'Indian']);
    });

    test('the creation state keeps the song and its name together', () {
      final s = VideoCreationState(videoFile: File('x.mp4'));
      s.setMusic(_track('a1', 'Pixelland', 'Happy'));
      expect(s.selectedMusicTitle, 'Pixelland');
      expect(s.selectedMusicArtist, 'Kevin MacLeod');
      s.setMusic(null);
      expect(s.selectedMusic, isNull);
      expect(s.selectedMusicTitle, isNull);
    });
  });

  group('MusicPickerSheet', () {
    late List<String?> moodsAsked;

    Future<MusicList> loader({String? query, String? mood}) async {
      moodsAsked.add(mood);
      final all = [
        _track('a1', 'Pixelland', 'Happy'),
        _track('b2', 'Vadodora', 'Indian'),
      ];
      return MusicList(
        items: all.where((t) => mood == null || t.mood == mood).toList(),
        moods: const ['Happy', 'Indian'],
      );
    }

    Future<void> pump(WidgetTester tester, MusicApplyCallback onApply, {MusicTrack? initial}) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => MusicPickerSheet(loader: loader, initialTrack: initial, onApply: onApply),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    setUp(() => moodsAsked = []);

    testWidgets('shows real songs, filters by mood and returns the chosen song', (tester) async {
      MusicTrack? picked;
      double? musicVol;
      await pump(tester, (t, _, m) {
        picked = t;
        musicVol = m;
      });

      expect(find.text('Pixelland'), findsOneWidget);
      expect(find.text('Vadodora'), findsOneWidget);
      expect(find.textContaining('CC BY 4.0'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Indian'));
      await tester.pumpAndSettle();
      expect(moodsAsked.last, 'Indian');
      expect(find.text('Pixelland'), findsNothing);

      await tester.tap(find.text('Use'));
      await tester.pump();
      expect(find.text('Selected ✓'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('music_done')));
      await tester.pumpAndSettle();

      expect(picked?.id, 'b2');
      expect(musicVol, 0.7);
    });

    testWidgets('Remove clears the song', (tester) async {
      var called = false;
      MusicTrack? picked = _track('a1', 'Pixelland', 'Happy');
      await pump(tester, (t, _, _) {
        called = true;
        picked = t;
      }, initial: picked);

      expect(find.textContaining('Using: Pixelland'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('music_remove')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('music_done')));
      await tester.pumpAndSettle();
      expect(called, isTrue);
      expect(picked, isNull);
    });
  });

  test('upload sends the song id and both volumes', () async {
    late String body;
    final client = MockClient((req) async {
      body = req.body;
      return http.Response('{"id":"v1","videoUrl":"/media/v1.mp4"}', 201);
    });
    final repo = RemotePostsRepository('https://api.tivoo.in', client: client);
    final dir = await Directory.systemTemp.createTemp('music_upload');
    addTearDown(() => dir.delete(recursive: true));
    final video = File('${dir.path}/v.mp4')..writeAsBytesSync([0, 0, 0, 1]);

    await repo.uploadVideo(
      video: video,
      token: 'test-token',
      author: const PostAuthor(id: 'u1', name: 'A', username: 'a', avatar: ''),
      musicTitle: 'Pixelland – Kevin MacLeod',
      musicId: 'a1',
      musicVolume: 0.65,
      originalVolume: 0.3,
    );

    expect(body, contains('name="music_id"\r\n\r\na1'));
    expect(body, contains('name="music_volume"\r\n\r\n0.65'));
    expect(body, contains('name="original_volume"\r\n\r\n0.30'));
  });

  test('upload without a song still sends the video sound (muted)', () async {
    late String body;
    final client = MockClient((req) async {
      body = req.body;
      return http.Response('{"id":"v2","videoUrl":"/media/v2.mp4"}', 201);
    });
    final repo = RemotePostsRepository('https://api.tivoo.in', client: client);
    final dir = await Directory.systemTemp.createTemp('mute_upload');
    addTearDown(() => dir.delete(recursive: true));
    final video = File('${dir.path}/v.mp4')..writeAsBytesSync([0, 0, 0, 1]);

    await repo.uploadVideo(
      video: video,
      token: 'test-token',
      author: const PostAuthor(id: 'u1', name: 'A', username: 'a', avatar: ''),
      originalVolume: 0,
    );

    expect(body, contains('name="original_volume"\r\n\r\n0.00'));
    expect(body, isNot(contains('name="music_id"')));
  });
}
