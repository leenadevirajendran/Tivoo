import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/features/messages/domain/models/chat_message.dart';

ChatMessage _m(String id, {required bool mine}) => ChatMessage(
      id: id,
      conversationId: 'c1',
      senderId: mine ? 'me' : 'anna',
      senderName: mine ? 'Me' : 'Anna',
      senderAvatar: '',
      text: id,
      timestamp: DateTime(2026, 12, 28),
      isMe: mine,
    );

void main() {
  final thread = [
    _m('a1', mine: false),
    _m('m1', mine: true),
    _m('a2', mine: false),
    _m('a3', mine: false),
    _m('a4', mine: false),
  ];

  test('divider goes above the oldest unread message from them', () {
    expect(firstUnreadIndex(thread, 1), 4);
    expect(firstUnreadIndex(thread, 3), 2);
  });

  test('my own messages are skipped when counting', () {
    expect(firstUnreadIndex(thread, 4), 0);
  });

  test('no unread means no divider', () {
    expect(firstUnreadIndex(thread, 0), -1);
    expect(firstUnreadIndex(const [], 2), -1);
  });

  test('more unread than loaded starts at the oldest loaded message from them', () {
    expect(firstUnreadIndex(thread, 9), 0);
    expect(firstUnreadIndex([_m('m0', mine: true), ...thread], 9), 1);
  });
}
