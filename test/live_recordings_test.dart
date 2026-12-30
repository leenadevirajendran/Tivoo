// Saved lives: the list, its buttons, and the API calls the screen makes.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:tivoo/features/live_recordings/data/live_recordings_api.dart';
import 'package:tivoo/features/live_recordings/presentation/my_lives_screen.dart';
import 'package:tivoo/features/live_stream/domain/models/live_room_models.dart';

Map<String, dynamic> _rec(String id, {String status = 'ready', double seconds = 300, bool canPost = true}) => {
      'id': id,
      'roomId': 'room_$id',
      'title': 'Live $id',
      'status': status,
      'durationSeconds': seconds,
      'sizeBytes': 1000,
      'thumbnailUrl': '',
      'canPostAsReel': canPost,
      'maxReelSeconds': 900,
      'error': status == 'failed' ? 'encoder died' : '',
      'endedAt': '2026-12-30T10:00:00',
      'expiresAt': DateTime.now().toUtc().add(const Duration(days: 30)).toIso8601String(),
      'createdAt': '2026-12-30T09:00:00',
    };

class _FakeServer {
  final calls = <String>[];
  Map<String, dynamic> list;
  _FakeServer(this.list);

  Future<http.Response> send(String method, String path, {Map<String, dynamic>? body}) async {
    calls.add('$method $path${body == null ? '' : ' ${jsonEncode(body)}'}');
    if (method == 'GET' && path == '/api/live/recordings') return http.Response(jsonEncode(list), 200);
    if (method == 'POST' && path.endsWith('/post')) return http.Response('{"id":"reel1"}', 201);
    if (method == 'DELETE') return http.Response('{"message":"Recording deleted"}', 200);
    return http.Response('{"detail":"nope"}', 404);
  }
}

Future<_FakeServer> _pump(WidgetTester tester, Map<String, dynamic> list) async {
  final server = _FakeServer(list);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      liveRecordingsApiProvider.overrideWithValue(LiveRecordingsApi(server.send)),
      liveReelPostedProvider.overrideWithValue((id) async => server.calls.add('posted $id')),
    ],
    child: const MaterialApp(home: MyLivesScreen()),
  ));
  await tester.pumpAndSettle();
  return server;
}

void main() {
  test('summary and list read the recording fields', () {
    final s = LiveSummary.fromJson({'roomId': 'r', 'durationSeconds': 60, 'recordingId': 'x', 'recordingStatus': 'recording'});
    expect((s.recordingId, s.recordingStatus), ('x', 'recording'));
    expect(LiveSummary.fromJson({'roomId': 'r'}).recordingStatus, '');

    final list = LiveRecordingList.fromJson({'recordings': [_rec('a')], 'keepDays': 30, 'enabled': true});
    expect((list.enabled, list.recordings.single.isReady, list.recordings.single.durationSeconds), (true, true, 300.0));
    expect(formatLength(3725), '1h 2m');
    expect(formatLength(605), '10m 05s');
  });

  testWidgets('each saved live shows the right buttons', (tester) async {
    await _pump(tester, {
      'enabled': true,
      'keepDays': 30,
      'recordings': [
        _rec('short'),
        _rec('long', seconds: 1800, canPost: false),
        _rec('saving', status: 'recording'),
        _rec('broken', status: 'failed'),
      ],
    });
    Finder inCard(String id, Finder f) => find.descendant(of: find.byKey(Key('recording_$id')), matching: f);

    expect(inCard('short', find.byKey(const Key('recording_post'))), findsOneWidget);
    expect(inCard('short', find.byKey(const Key('recording_download'))), findsOneWidget);
    expect(inCard('long', find.byKey(const Key('recording_post'))), findsNothing);
    expect(inCard('long', find.textContaining('download only')), findsOneWidget);
    expect(inCard('saving', find.textContaining('Saving your live')), findsOneWidget);
    expect(inCard('saving', find.byKey(const Key('recording_delete'))), findsNothing);
    expect(inCard('broken', find.textContaining("Couldn't save")), findsOneWidget);
    expect(inCard('broken', find.byKey(const Key('recording_download'))), findsNothing);
    expect(find.textContaining('deleted after 30 days'), findsOneWidget);
  });

  testWidgets('post as reel sends caption and audience, delete asks first', (tester) async {
    final server = await _pump(tester, {'enabled': true, 'keepDays': 30, 'recordings': [_rec('a')]});

    await tester.tap(find.byKey(const Key('recording_post')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('recording_caption')), 'My best live');
    await tester.tap(find.text('Followers'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('recording_post_submit')));
    await tester.pumpAndSettle();
    expect(server.calls, contains('POST /api/live/recordings/a/post {"caption":"My best live","audience":"Followers Only"}'));
    expect(server.calls, contains('posted reel1'));

    await tester.tap(find.byKey(const Key('recording_delete')));
    await tester.pumpAndSettle();
    expect(server.calls.where((c) => c.startsWith('DELETE')), isEmpty);
    await tester.tap(find.byKey(const Key('recording_delete_confirm')));
    await tester.pumpAndSettle();
    expect(server.calls, contains('DELETE /api/live/recordings/a'));
    await tester.pump(const Duration(seconds: 5)); // let the toasts finish
  });

  testWidgets('empty list explains how saving works, or that it is not available', (tester) async {
    await _pump(tester, {'enabled': true, 'keepDays': 30, 'recordings': []});
    expect(find.textContaining('Turn on "Save"'), findsOneWidget);
    await _pump(tester, {'enabled': false, 'keepDays': 30, 'recordings': []});
    expect(find.textContaining('not available yet'), findsOneWidget);
  });
}
