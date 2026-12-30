import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/features/messages/domain/models/chat_message.dart';
import 'package:tivoo/features/messages/presentation/controllers/messages_controller.dart';
import 'package:tivoo/features/profile/domain/models/user_profile_model.dart';

void main() {
  final now = DateTime(2026, 12, 30, 12);

  test('activity words like Instagram', () {
    expect(activityLabel(isOnline: true, now: now), 'Active now');
    expect(activityLabel(isOnline: false, lastActiveAt: now.subtract(const Duration(seconds: 70)), now: now),
        'Active now');
    expect(activityLabel(isOnline: false, lastActiveAt: now.subtract(const Duration(minutes: 12)), now: now),
        'Active 12m ago');
    expect(activityLabel(isOnline: false, lastActiveAt: now.subtract(const Duration(hours: 3)), now: now),
        'Active 3h ago');
    expect(activityLabel(isOnline: false, lastActiveAt: now.subtract(const Duration(hours: 25)), now: now), isNull);
    expect(activityLabel(isOnline: false, now: now), isNull); // hidden
  });

  test('inbox reads peerOnline and peerLastActiveAt from the server', () async {
    SharedPreferences.setMockInitialValues({'tivoo_access_token': 'token'});
    final seen = DateTime.now().toUtc().subtract(const Duration(minutes: 7));
    final client = MockClient((req) async => http.Response(
          jsonEncode({
            'conversations': [
              {'id': 'c1', 'peerId': 'p1', 'peerName': 'A', 'lastMessage': '', 'peerOnline': false,
               'peerLastActiveAt': seen.toIso8601String()},
              {'id': 'c2', 'peerId': 'p2', 'peerName': 'B', 'lastMessage': ''},
            ],
          }),
          200,
        ));
    final c = MessagesController(null, client);
    await c.fetchConversations();
    final a = c.state.conversations.first;
    final b = c.state.conversations.last;
    expect(a.isOnline, isFalse);
    expect(activityLabel(isOnline: a.isOnline, lastActiveAt: a.lastActiveAt), 'Active 7m ago');
    expect(b.isOnline, isFalse); // missing = not active (no longer "always online")
    expect(b.lastActiveAt, isNull);
  });

  test('a profile without isOnline is not shown as online', () {
    final p = UserProfileModel.fromJson({'id': 'u1', 'username': 'x', 'name': 'X'});
    expect(p.isOnline, isFalse);
    expect(p.lastActiveAt, isNull);
  });
}
