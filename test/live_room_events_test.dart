import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/core/config/api_config.dart';
import 'package:tivoo/features/live_stream/domain/models/live_comment.dart';
import 'package:tivoo/features/live_stream/presentation/controllers/live_stream_controller.dart';
import 'package:tivoo/features/live_stream/presentation/widgets/live_chat_list_view.dart';

void main() {
  group('LiveComment DTO contract tests', () {
    test('parses senderUsername and resolves relative senderAvatar', () {
      final comment = LiveComment.fromJson(
        {
          'id': 'msg-1',
          'senderId': 'user-42',
          'senderName': 'Ananya Rao',
          'senderUsername': 'ananya_rao',
          'senderAvatar': '/media/avatars/ananya.jpg',
          'messageType': 'chat',
          'content': 'Hello everyone!',
          'createdAt': '2026-12-02T09:00:00Z',
        },
        baseUrl: ApiConfig.baseUrl,
      );

      expect(comment.id, 'msg-1');
      expect(comment.senderId, 'user-42');
      expect(comment.userName, 'ananya_rao');
      expect(comment.userAvatarUrl, '${ApiConfig.baseUrl}/media/avatars/ananya.jpg');
      expect(comment.message, 'Hello everyone!');
      expect(comment.type, LiveCommentType.chat);
    });

    test('falls back to Tivoo user when sender fields are placeholder or blank', () {
      final comment = LiveComment.fromJson({
        'id': 'msg-2',
        'senderName': 'Viewer',
        'senderUsername': 'viewer',
        'senderAvatar': '',
        'messageType': 'barrage',
        'content': 'Nice stream!',
      });

      expect(comment.userName, 'Tivoo user');
      expect(comment.userAvatarUrl, isNull);
      expect(comment.isBarrage, isTrue);
    });
  });

  group('LiveStreamController backend snake_case events', () {
    test('handles live_chat, live_barrage, live_like, viewer_count_updated, gift_sent, room_started, room_ended', () {
      final controller = LiveStreamController();

      // 1. live_chat
      controller.handleSocketEvent('live_chat', {
        'id': 'c-1',
        'senderId': 'u-1',
        'senderUsername': 'kiran_v',
        'senderName': 'Kiran',
        'senderAvatar': 'https://cdn.example.com/kiran.jpg',
        'messageType': 'chat',
        'content': 'Hey host!',
      });
      expect(controller.state.comments.length, 1);
      expect(controller.state.comments.first.userName, 'kiran_v');
      expect(controller.state.comments.first.userAvatarUrl, 'https://cdn.example.com/kiran.jpg');

      // Duplicate id is ignored
      controller.handleSocketEvent('live_chat', {
        'id': 'c-1',
        'senderUsername': 'kiran_v',
        'content': 'Hey host!',
      });
      expect(controller.state.comments.length, 1);

      // 2. live_barrage
      controller.handleSocketEvent('live_barrage', {
        'id': 'c-2',
        'senderUsername': 'maya_99',
        'messageType': 'barrage',
        'content': 'Barrage test!',
      });
      expect(controller.state.comments.length, 2);
      expect(controller.state.comments[1].isBarrage, isTrue);

      // 3. viewer_count_updated
      controller.handleSocketEvent('viewer_count_updated', {
        'roomId': 'room-1',
        'viewerCount': 18,
      });
      expect(controller.state.viewerCount, 18);

      // 4. live_like
      controller.handleSocketEvent('live_like', {
        'roomId': 'room-1',
        'userId': 'u-1',
        'likesCount': 55,
      });
      expect(controller.state.likesCount, 55);

      // 5. gift_sent
      controller.handleSocketEvent('gift_sent', {
        'transactionId': 'tx-99',
        'giftId': 'gift-uuid-rose',
        'giftCode': 'gift_rose',
        'giftName': 'Rose',
        'icon': '🌹',
        'animationUrl': 'assets/gift_rose.webp',
        'senderId': 'u-2',
        'senderName': 'Rohan Verma',
        'senderUsername': 'rohan_v',
        'quantity': 1,
        'totalCoins': 10,
      });
      expect(controller.state.latestGiftEvent?.senderName, 'rohan_v');
      expect(controller.state.latestGiftEvent?.gift.name, 'Rose');
      expect(controller.state.comments.last.type, LiveCommentType.gift);
      expect(controller.state.comments.last.userName, 'rohan_v');
      expect(controller.state.comments.last.message, 'sent a Rose 🌹');

      // 6. room_ended & room_started
      controller.handleSocketEvent('room_ended', {
        'roomId': 'room-1',
        'endedAt': '2026-12-02T09:05:00Z',
      });
      expect(controller.state.isRoomEnded, isTrue);
      expect(controller.state.viewerCount, 0);

      controller.handleSocketEvent('room_started', {
        'roomId': 'room-1',
        'startedAt': '2026-12-02T09:06:00Z',
      });
      expect(controller.state.isRoomEnded, isFalse);

      // 7. Old event names are no longer handled
      controller.handleSocketEvent('live.viewer_count', {'count': 999});
      expect(controller.state.viewerCount, 0);

      controller.dispose();
    });

    test('addUserComment does not insert fake optimistic local message', () async {
      final controller = LiveStreamController();
      await controller.addUserComment('Hello from client');
      expect(controller.state.comments, isEmpty);
      controller.dispose();
    });
  });

  group('LiveChatListView real messages without mock fallbacks', () {
    testWidgets('shows empty list when no comments and displays gift text dynamically',
        (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: LiveChatListView(comments: []),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Lucas_Gamer'), findsNothing);
      expect(find.text('Aurora_X'), findsNothing);

      final giftComment = LiveComment(
        id: 'g-1',
        userName: 'arjun_k',
        message: 'sent a Royal Crown 👑',
        type: LiveCommentType.gift,
        timestamp: DateTime.now(),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LiveChatListView(comments: [giftComment]),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('arjun_k'), findsOneWidget);
      expect(find.text('sent a Royal Crown 👑'), findsOneWidget);
      expect(find.text('Sent a Rose '), findsNothing);
    });
  });
}
