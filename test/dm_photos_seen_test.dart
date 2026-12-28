import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/features/messages/domain/models/chat_message.dart';
import 'package:tivoo/features/messages/presentation/controllers/messages_controller.dart';

Map<String, dynamic> _serverMsg(String id, {String type = 'text', String content = 'hi', String? mediaUrl, bool read = false}) => {
      'id': id,
      'conversationId': 'c1',
      'senderId': 'peer',
      'recipientId': 'me',
      'senderName': 'Anna',
      'senderAvatar': '',
      'content': content,
      'messageType': type,
      'mediaUrl': mediaUrl,
      'isRead': read,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'tivoo_access_token': 'token'}));

  test('a photo is uploaded first, then sent as an image message', () async {
    final dir = await Directory.systemTemp.createTemp('dm_photo');
    final photo = File('${dir.path}/p.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);
    final calls = <String>[];
    Map<String, dynamic>? sentBody;
    final client = MockClient((req) async {
      calls.add('${req.method} ${req.url.path}');
      if (req.url.path == '/api/dm/media') {
        return http.Response(jsonEncode({'mediaUrl': '/media/dm/me/a.jpg', 'width': 10, 'height': 10}), 201);
      }
      if (req.url.path.endsWith('/messages') && req.method == 'POST') {
        sentBody = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'id': 'srv1'}), 201);
      }
      return http.Response('{}', 200);
    });
    final c = MessagesController(null, client);

    await c.sendImage(peerId: 'peer', localPath: photo.path);

    expect(calls.take(2), ['POST /api/dm/media', 'POST /api/dm/with/peer/messages']);
    expect(sentBody, {'messageType': 'image', 'mediaUrl': '/media/dm/me/a.jpg', 'content': ''});
    final msg = c.state.threadMessages['peer']!.single;
    expect(msg.id, 'srv1');
    expect(msg.type, MessageType.image);
    expect(msg.status, MessageStatus.delivered);
    await dir.delete(recursive: true);
  });

  test('a message that fails is marked "not sent" and retry sends it again', () async {
    var fail = true;
    final client = MockClient((req) async {
      if (req.method == 'POST') {
        return fail ? http.Response('oops', 500) : http.Response(jsonEncode({'id': 'srv2'}), 201);
      }
      return http.Response('{}', 200);
    });
    final c = MessagesController(null, client);

    await c.sendMessage(peerId: 'peer', text: 'hello');
    final failed = c.state.threadMessages['peer']!.single;
    expect(failed.status, MessageStatus.failed);

    fail = false;
    await c.retry(peerId: 'peer', messageId: failed.id);
    final sent = c.state.threadMessages['peer']!.single;
    expect(sent.text, 'hello');
    expect(sent.status, MessageStatus.delivered);
    expect(sent.id, 'srv2');
  });

  test('"Seen" arrives: my messages to that person turn read', () async {
    final client = MockClient((req) async {
      if (req.method == 'POST') return http.Response(jsonEncode({'id': 'srv3'}), 201);
      return http.Response('{}', 200);
    });
    final c = MessagesController(null, client);
    await c.sendMessage(peerId: 'peer', text: 'are you there?');
    expect(c.state.threadMessages['peer']!.single.status, MessageStatus.delivered);

    c.applyRead('someone_else');
    expect(c.state.threadMessages['peer']!.single.status, MessageStatus.delivered);

    c.applyRead('peer');
    expect(c.state.threadMessages['peer']!.single.status, MessageStatus.read);
  });

  test('reloading a chat keeps messages that have not gone through, and hides the photo placeholder text', () async {
    final client = MockClient((req) async {
      if (req.method == 'POST') return http.Response('down', 503);
      return http.Response.bytes(
        utf8.encode(jsonEncode({
          'messages': [
            _serverMsg('m1'),
            _serverMsg('m2', type: 'image', content: '📷 Photo', mediaUrl: '/media/dm/peer/x.jpg'),
          ],
        })),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final c = MessagesController(null, client);
    await c.sendMessage(peerId: 'peer', text: 'unsent');
    await c.fetchThreadMessages('peer');

    final thread = c.state.threadMessages['peer']!;
    expect(thread.map((m) => m.text), ['hi', '', 'unsent']);
    expect(thread[1].mediaPath, '/media/dm/peer/x.jpg');
    expect(thread.last.status, MessageStatus.failed);
  });

  test('a chat room invite is sent as an invite and shows as a card', () async {
    Map<String, dynamic>? sent;
    final client = MockClient((req) async {
      sent = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({
          ..._serverMsg('inv1', type: 'room_invite', content: 'Chat room invite'),
          'senderId': 'me',
          'roomInvite': {'roomId': 'r1', 'topic': 'Night chat', 'hostName': 'Leena', 'hostAvatar': '/media/a.jpg', 'isOpen': true},
        }),
        201,
      );
    });
    final c = MessagesController(null, client);

    expect(await c.sendRoomInvite(peerId: 'peer', roomId: 'r1'), isNull);
    expect(sent, {'messageType': 'room_invite', 'roomId': 'r1'});
    final card = c.state.threadMessages['peer']!.single;
    expect(card.type, MessageType.roomInvite);
    expect(card.roomInvite!.roomId, 'r1');
    expect(card.roomInvite!.topic, 'Night chat');
    expect(card.roomInvite!.isOpen, isTrue);
    expect(card.roomInvite!.hostAvatar, endsWith('/media/a.jpg'));
  });

  test('a new message shows a banner without its text, and a badge for unread chats', () {
    final c = MessagesController(null, MockClient((_) async => http.Response('{}', 200)));
    Map<String, dynamic> msg(String from) => {
          ..._serverMsg('x', content: 'my secret text'),
          'senderId': from,
          'senderUsername': from,
        };

    c.receiveIncoming(msg('anna'));
    expect(c.state.incoming!.title, 'anna');
    expect(c.state.incoming!.message, 'sent you a message');
    expect(c.state.incomingId, 1);

    c.receiveIncoming(msg('anna'));
    expect(c.state.incoming!.message, '2 new messages');

    c.receiveIncoming(msg('bala'));
    expect(c.state.incoming!.title, '3 new messages');
    expect(c.state.incoming!.message, 'From 2 people');
    expect('${c.state.incoming!.title} ${c.state.incoming!.message}', isNot(contains('secret')));

    // Nothing pops up for the chat that is already open.
    c.setOpenChat('anna');
    c.receiveIncoming(msg('anna'));
    expect(c.state.incomingId, 3);
  });
}
