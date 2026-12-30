import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/core/services/session_storage.dart';
import 'package:tivoo/features/activity/presentation/controllers/activity_controller.dart';
import 'package:tivoo/features/explore/domain/models/video_post.dart';
import 'package:tivoo/features/settings/domain/models/app_settings_model.dart';

Map<String, dynamic> _note(String id) => {
      'id': id,
      'notificationType': 'video_liked',
      'title': 'Liked your reel',
      'body': 'b',
      'isRead': false,
      'data': <String, dynamic>{},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SessionStorage.updateTokens(accessToken: 'test_token', refreshToken: 'test_refresh');
  });

  group('Hide notifications', () {
    late List<String> deletes;
    late int deleteStatus;

    ActivityController build() => ActivityController(
          null,
          MockClient((req) async {
            if (req.method == 'GET') {
              return http.Response(
                jsonEncode({
                  'notifications': [_note('n1'), _note('n2')],
                  'unreadCount': 2,
                  'total': 2,
                }),
                200,
              );
            }
            deletes.add('${req.method} ${req.url.path}');
            return http.Response(jsonEncode({'deletedCount': 1, 'unreadCount': 1}), deleteStatus);
          }),
          false,
        );

    setUp(() {
      deletes = [];
      deleteStatus = 200;
    });

    test('hiding one removes it and asks the server', () async {
      final c = build();
      await c.fetchNotifications();
      expect(await c.hideNotification('n1'), isTrue);
      expect(c.state.allActivities.map((a) => a.id), ['n2']);
      expect(c.state.unreadCount, 1);
      expect(deletes, ['DELETE /api/notifications/n1']);
    });

    test('it comes back when the server refuses', () async {
      deleteStatus = 500;
      final c = build();
      await c.fetchNotifications();
      expect(await c.hideNotification('n1'), isFalse);
      expect(c.state.allActivities.map((a) => a.id), ['n1', 'n2']);
    });

    test('Clear all empties the list', () async {
      final c = build();
      await c.fetchNotifications();
      expect(await c.clearAll(), isTrue);
      expect(c.state.allActivities, isEmpty);
      expect(deletes, ['DELETE /api/notifications']);
    });
  });

  group('Reel downloads', () {
    test('the account switch is off until the server says on', () {
      const start = AppSettingsState();
      expect(start.privacy.allowReelDownloads, isFalse);
      expect(start.withPreferences({'allowReelDownloads': true}).privacy.allowReelDownloads, isTrue);
    });

    test('a reel without the flag cannot be downloaded', () {
      final post = VideoPost.fromJson({'id': 'v1', 'authorId': 'a', 'videoUrl': '/m/v1.mp4'});
      expect(post.allowDownloads, isFalse);
      final allowed = VideoPost.fromJson({'id': 'v2', 'authorId': 'a', 'videoUrl': '/m/v2.mp4', 'allowDownloads': true});
      expect(allowed.allowDownloads, isTrue);
    });
  });
}
