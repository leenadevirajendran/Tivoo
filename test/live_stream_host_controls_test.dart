import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/features/broadcast/domain/models/live_filter.dart';
import 'package:tivoo/features/broadcast/presentation/widgets/live_filter_layer.dart';
import 'package:tivoo/features/live_stream/data/live_api.dart';
import 'package:tivoo/features/live_stream/domain/models/live_comment.dart';
import 'package:tivoo/features/live_stream/domain/models/live_room_models.dart';
import 'package:tivoo/features/live_stream/presentation/controllers/live_stream_controller.dart';
import 'package:tivoo/features/live_stream/presentation/widgets/host_live_controls.dart';
import 'package:tivoo/features/live_stream/presentation/widgets/live_chat_list_view.dart';

Map<String, dynamic> _comment(String id, {bool pinned = false}) => {
      'id': id,
      'roomId': 'room1',
      'senderId': 'u_anna',
      'senderName': 'Anna',
      'senderUsername': 'anna',
      'senderAvatar': '',
      'messageType': 'chat',
      'content': 'hello $id',
      'colorHex': '#FFFFFF',
      'isPinned': pinned,
      'createdAt': '2026-12-21T10:00:00Z',
    };

void main() {
  group('LiveFilter ids match the backend', () {
    test('every backend id round-trips, unknown ids fall back to none', () {
      const backendIds = [
        'none', 'warm', 'cool', 'vintage', 'mono', 'glow', 'soft', 'frame_gold', 'frame_neon', //
      ];
      expect(LiveFilter.values.map((f) => f.id), backendIds);
      for (final id in backendIds) {
        expect(LiveFilter.fromId(id).id, id);
      }
      expect(LiveFilter.fromId('bunny_ears'), LiveFilter.none);
      expect(LiveFilter.fromId(null), LiveFilter.none);
      expect(LiveFilter.frameGold.isFrame, isTrue);
      expect(LiveFilter.warm.isFrame, isFalse);
    });
  });

  group('Live API models', () {
    test('settings, pinned, viewers and summary parse the server JSON', () {
      final settings = LiveRoomSettings.fromJson({'roomId': 'room1', 'allowChat': false, 'activeFilter': 'mono'});
      expect(settings.allowChat, isFalse);
      expect(settings.activeFilter, LiveFilter.mono);

      final pinned = LivePinnedMessage.fromJson({'roomId': 'room1', 'pinnedMessage': _comment('m1', pinned: true)});
      expect(pinned.pinned?.id, 'm1');
      expect(pinned.pinned?.isPinned, isTrue);
      expect(LivePinnedMessage.fromJson({'roomId': 'room1', 'pinnedMessage': null}).pinned, isNull);

      final viewers = LiveViewerList.fromJson({
        'roomId': 'room1',
        'viewerCount': 1,
        'viewers': [
          {'userId': 'u_anna', 'name': 'Anna', 'username': 'anna', 'avatarUrl': '', 'isVerified': true,
           'joinedAt': '2026-12-21T10:00:00Z'},
        ],
      });
      expect(viewers.viewers.single.username, 'anna');
      expect(viewers.viewers.single.isVerified, isTrue);

      final summary = LiveSummary.fromJson({
        'roomId': 'room1', 'status': 'ended', 'durationSeconds': 1830, 'peakViewers': 4, 'totalViewers': 9,
        'likesCount': 120, 'commentsCount': 33, 'newFollowers': 2, 'totalGiftsDiamonds': 0,
      });
      expect(summary.duration, const Duration(minutes: 30, seconds: 30));
      expect(summary.newFollowers, 2);

      final connect = LiveConnectInfo.fromJson(
        {'provider': 'livekit', 'serverUrl': 'wss://live.tivoo.in', 'token': 'jwt', 'role': 'viewer'},
      );
      expect(connect.canConnect, isTrue);
      expect(LiveConnectInfo.fromJson({'provider': 'rtmp', 'token': null}).canConnect, isFalse);
    });
  });

  group('LiveStreamController follows the host live events', () {
    test('settings, pin and host connection events update the state', () {
      final controller = LiveStreamController();
      addTearDown(controller.dispose);

      controller.handleSocketEvent('room_settings_updated', {
        'roomId': 'room1',
        'allowChat': false,
        'activeFilter': 'warm',
      });
      expect(controller.state.allowChat, isFalse);
      expect(controller.state.activeFilter, LiveFilter.warm);
      expect(controller.state.notice, 'The host turned off commenting');

      controller.handleSocketEvent('live_pinned', {'roomId': 'room1', 'pinnedMessage': _comment('m1', pinned: true)});
      expect(controller.state.pinned?.id, 'm1');
      controller.handleSocketEvent('live_pinned', {'roomId': 'room1', 'pinnedMessage': null});
      expect(controller.state.pinned, isNull);

      controller.handleSocketEvent('host_connection', {'roomId': 'room1', 'connected': false});
      expect(controller.state.hostConnected, isFalse);
      controller.handleSocketEvent('host_connection', {'roomId': 'room1', 'connected': true});
      expect(controller.state.hostConnected, isTrue);
    });

    test('server errors become a one-off notice, and comments are refused while off', () async {
      final controller = LiveStreamController();
      addTearDown(controller.dispose);

      controller.handleSocketEvent('error', {'message': 'The host removed you from this live'});
      expect(controller.state.notice, 'The host removed you from this live');
      final firstId = controller.state.noticeId;

      controller.handleSocketEvent('room_settings_updated', {'roomId': 'r', 'allowChat': false, 'activeFilter': 'none'});
      await controller.addUserComment('hi');
      expect(controller.state.noticeId, greaterThan(firstId));
      expect(controller.state.comments, isEmpty);
    });
  });

  group('Live filter widgets', () {
    testWidgets('colour filters use one ColorFiltered; none passes the video through', (tester) async {
      await tester.pumpWidget(const Directionality(
        textDirection: TextDirection.ltr,
        child: LiveFilterView(filter: LiveFilter.none, child: SizedBox(key: Key('video'))),
      ));
      expect(find.byType(ColorFiltered), findsNothing);
      expect(find.byKey(const Key('video')), findsOneWidget);

      await tester.pumpWidget(const Directionality(
        textDirection: TextDirection.ltr,
        child: LiveFilterView(filter: LiveFilter.vintage, child: SizedBox(key: Key('video'))),
      ));
      expect(find.byType(ColorFiltered), findsOneWidget);
    });

    testWidgets('frames draw a border over the video', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: LiveFilterView(filter: LiveFilter.frameNeon, child: SizedBox.expand(key: Key('video'))),
      ));
      expect(find.byKey(const Key('video')), findsOneWidget);
      expect(
        find.descendant(of: find.byType(LiveFilterView), matching: find.byType(CustomPaint)),
        findsWidgets,
      );
    });

    testWidgets('the picker shows every filter and reports the tapped one', (tester) async {
      LiveFilter? picked;
      tester.view.physicalSize = const Size(1800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: LiveFilterPicker(selected: LiveFilter.none, onSelected: (f) => picked = f),
        ),
      ));
      for (final filter in LiveFilter.values) {
        expect(find.text(filter.label), findsOneWidget);
      }
      await tester.tap(find.text('Warm'));
      expect(picked, LiveFilter.warm);
    });
  });

  group('Host comment controls', () {
    testWidgets('long-press on a comment opens pin and remove for the host', (tester) async {
      LiveComment? pinned;
      String? removed;
      final comment = LiveComment.fromJson(_comment('m1'));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => LiveChatListView(
              comments: [comment],
              isCreator: true,
              onHostLongPress: (c) => HostCommentActions.show(
                context,
                comment: c,
                isPinned: false,
                hostId: 'u_host',
                onPin: (c) async => pinned = c,
                onRemove: (id) async {
                  removed = id;
                  return true;
                },
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.longPress(find.textContaining('hello m1'));
      await tester.pumpAndSettle();
      expect(find.text('Pin comment'), findsOneWidget);
      expect(find.text('Remove anna'), findsOneWidget);

      await tester.tap(find.text('Pin comment'));
      await tester.pumpAndSettle();
      expect(pinned?.id, 'm1');

      await tester.longPress(find.textContaining('hello m1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove anna'));
      await tester.pumpAndSettle();
      expect(find.text('Remove anna?'), findsOneWidget); // confirmation first
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(removed, 'u_anna');
    });

    testWidgets('the host cannot remove themselves', (tester) async {
      final own = LiveComment.fromJson({..._comment('m2'), 'senderId': 'u_host'});
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => HostCommentActions.show(
                context,
                comment: own,
                isPinned: true,
                hostId: 'u_host',
                onPin: (_) async {},
                onRemove: (_) async => true,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Unpin comment'), findsOneWidget);
      expect(find.text('Remove anna'), findsNothing);
      expect(find.byIcon(Icons.person_remove_alt_1_rounded), findsNothing);
    });
  });
}
