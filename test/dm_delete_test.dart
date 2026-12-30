import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/features/messages/presentation/controllers/messages_controller.dart';

Map<String, dynamic> _msg(String id, String text) => {
      'id': id,
      'conversationId': 'c1',
      'senderId': 'me',
      'recipientId': 'peer',
      'senderName': 'Me',
      'senderAvatar': '',
      'content': text,
      'messageType': 'text',
      'isRead': false,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'tivoo_access_token': 'token'}));

  MockClient server(List<String> calls, {int deleteStatus = 200}) => MockClient((req) async {
        calls.add('${req.method} ${req.url.path}${req.url.query.isEmpty ? '' : '?${req.url.query}'}');
        if (req.method == 'DELETE') {
          return deleteStatus == 200
              ? http.Response('{}', 200)
              : http.Response(jsonEncode({'detail': 'You can only unsend your own messages'}), deleteStatus);
        }
        if (req.url.path == '/api/dm/conversations') {
          return http.Response(
            jsonEncode({
              'conversations': [
                {'id': 'c1', 'peerId': 'peer', 'peerName': 'Anna', 'lastMessage': 'b', 'unreadCount': 0},
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'messages': [_msg('m1', 'a'), _msg('m2', 'b')]}), 200);
      });

  test('unsend asks the server for everyone and removes the message', () async {
    final calls = <String>[];
    final c = MessagesController(null, server(calls));
    await c.fetchThreadMessages('peer');

    expect(await c.unsendMessage('m2'), isNull);
    expect(calls, contains('DELETE /api/dm/messages/m2?scope=everyone'));
    expect(c.state.threadMessages['peer']!.map((m) => m.id), ['m1']);
  });

  test('delete for you uses scope=me', () async {
    final calls = <String>[];
    final c = MessagesController(null, server(calls));
    await c.fetchThreadMessages('peer');

    expect(await c.deleteMessageForMe('m1'), isNull);
    expect(calls, contains('DELETE /api/dm/messages/m1?scope=me'));
    expect(c.state.threadMessages['peer']!.map((m) => m.id), ['m2']);
  });

  test('a refused unsend keeps the message and returns the reason', () async {
    final calls = <String>[];
    final c = MessagesController(null, server(calls, deleteStatus: 403));
    await c.fetchThreadMessages('peer');

    expect(await c.unsendMessage('m1'), 'You can only unsend your own messages');
    expect(c.state.threadMessages['peer']!.length, 2);
  });

  test('delete chat removes it from the inbox and drops its messages', () async {
    final calls = <String>[];
    final c = MessagesController(null, server(calls));
    await c.fetchConversations();
    await c.fetchThreadMessages('peer');

    expect(await c.deleteChat('peer'), isNull);
    expect(calls, contains('DELETE /api/dm/conversations/c1'));
    expect(c.state.conversations, isEmpty);
    expect(c.state.threadMessages.containsKey('peer'), isFalse);
  });

  test('an unsent message from the other side disappears', () async {
    final c = MessagesController(null, server(<String>[]));
    await c.fetchThreadMessages('peer');
    c.removeMessageLocally('m1');
    expect(c.state.threadMessages['peer']!.map((m) => m.id), ['m2']);
  });
}
