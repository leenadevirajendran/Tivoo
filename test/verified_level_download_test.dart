// Verified tick, gifter level and signed reel download links: the app shows only what the
// server sends.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:tivoo/features/explore/data/reel_downloader.dart';
import 'package:tivoo/features/home/presentation/controllers/home_controller.dart';
import 'package:tivoo/features/live_stream/domain/models/live_comment.dart';
import 'package:tivoo/features/live_stream/presentation/widgets/live_chat_list_view.dart';
import 'package:tivoo/features/profile/domain/models/user_profile_model.dart';

Map<String, dynamic> _room({bool? verified}) => {
      'id': 'r1',
      'hostId': 'h1',
      'hostUsername': 'anna',
      'status': 'live',
      'viewerCount': 3,
      'hostVerified': ?verified,
    };

void main() {
  test('live cards show a tick only when the server says the host is verified', () {
    expect(liveCardFromRoomJson(_room()).isVerified, isFalse);
    expect(liveCardFromRoomJson(_room(verified: false)).isVerified, isFalse);
    expect(liveCardFromRoomJson(_room(verified: true)).isVerified, isTrue);
  });

  test('profiles read the gifter level from the server', () {
    final p = UserProfileModel.fromJson({'id': 'u1', 'name': 'A', 'username': 'a', 'gifterLevel': 15});
    expect(p.gifterLevel, 15);
    expect(UserProfileModel.fromJson({'id': 'u2', 'name': 'B', 'username': 'b'}).gifterLevel, 0);
    expect(p.toJson()['gifterLevel'], 15);
  });

  testWidgets('live chat shows the tick and level from the message', (tester) async {
    final withBoth = LiveComment.fromJson({
      'id': 'm1',
      'senderUsername': 'fan',
      'content': 'hi',
      'senderVerified': true,
      'senderGifterLevel': 5,
    });
    expect((withBoth.senderVerified, withBoth.gifterLevel), (true, 5));

    await tester.pumpWidget(MaterialApp(home: Row(children: [LiveSenderBadges(comment: withBoth)])));
    expect(find.byKey(const Key('live_chat_verified')), findsOneWidget);
    expect(find.text('Lv 5'), findsOneWidget);

    final plain = LiveComment.fromJson({'id': 'm2', 'senderUsername': 'new', 'content': 'yo'});
    await tester.pumpWidget(MaterialApp(home: Row(children: [LiveSenderBadges(comment: plain)])));
    expect(find.byKey(const Key('live_chat_verified')), findsNothing);
    expect(find.byKey(const Key('live_chat_level')), findsNothing);
  });

  group('signed download links', () {
    test('asks the server for this reel and returns its link', () async {
      String? asked;
      final url = await ReelDownloader.fetchSignedUrl('v1', (path) async {
        asked = path;
        return http.Response('{"url":"/api/videos/v1/download?u=x&exp=1&sig=s","expiresAt":"2026-12-30T10:00:00Z"}', 200);
      });
      expect(asked, '/api/videos/v1/download-link');
      expect(url, '/api/videos/v1/download?u=x&exp=1&sig=s');
    });

    test('shows the server reason when downloads are not allowed', () async {
      Future<http.Response> refuse(String _) async =>
          http.Response('{"error":"x","detail":"The creator doesn\'t allow downloads of this reel."}', 403);
      expect(
        () => ReelDownloader.fetchSignedUrl('v1', refuse),
        throwsA(isA<ReelDownloadException>()
            .having((e) => e.message, 'message', "The creator doesn't allow downloads of this reel.")),
      );
      expect(
        () => ReelDownloader.fetchSignedUrl('v1', (_) async => http.Response('', 401)),
        throwsA(isA<ReelDownloadException>().having((e) => e.message, 'message', contains('log in'))),
      );
    });
  });
}
