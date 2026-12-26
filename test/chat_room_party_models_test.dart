import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/features/chat_room/data/chat_room_data.dart';
import 'package:tivoo/features/chat_room/data/party_models.dart';
import 'package:tivoo/features/chat_room/widgets/room_dialogs.dart';
import 'package:tivoo/features/chat_room/widgets/room_list_view.dart';

Map<String, dynamic> _roomJson() => {
      'id': 'room-1',
      'host': {'userId': 'host-1', 'name': 'Diya', 'username': 'diya', 'isVerified': true},
      'topic': 'Late night music',
      'tag': 'Audio Party',
      'status': 'live',
      'seatCount': 9,
      'listenerCount': 12,
      'seats': [
        {'userId': 'host-1', 'name': 'Diya', 'username': 'diya', 'index': 0, 'isHost': true, 'micOn': true},
        {'userId': 'me', 'name': 'Me', 'username': '', 'index': 4, 'micOn': false},
      ],
      'isHost': false,
      'mySeatIndex': 4,
      'myRequestStatus': null,
      'pendingRequests': [
        {'id': 'req-1', 'userId': 'u-2', 'name': 'Arun', 'username': 'arun', 'seatIndex': 2, 'status': 'pending'},
      ],
    };

void main() {
  group('PartyRoom', () {
    test('reads the server room', () {
      final room = PartyRoom.fromJson(_roomJson());
      expect(room.id, 'room-1');
      expect(room.host.displayName, 'diya');
      expect(room.listenerCount, 12);
      expect(room.seats, hasLength(2));
      expect(room.isSeated, isTrue);
      expect(room.isRequestPending, isFalse);
      expect(room.seatOf('me')!.micOn, isFalse);
      expect(room.pendingRequests.single.seatIndex, 2);
    });

    test('withSeats works out my seat again', () {
      final room = PartyRoom.fromJson(_roomJson());
      final hostOnly = room.withSeats([room.seatAt(0)!], myId: 'me');
      expect(hostOnly.isSeated, isFalse);
      final moved = room.withSeats(
        [room.seatAt(0)!, PartySeat(user: room.seatOf('me')!.user, index: 7)],
        myId: 'me',
      );
      expect(moved.mySeatIndex, 7);
    });

    test('a pending request only counts while not seated', () {
      final json = _roomJson()
        ..['mySeatIndex'] = null
        ..['myRequestStatus'] = 'pending';
      expect(PartyRoom.fromJson(json).isRequestPending, isTrue);
    });

    test('ended clears the seats', () {
      final ended = PartyRoom.fromJson(_roomJson()).ended();
      expect(ended.isEnded, isTrue);
      expect(ended.seats, isEmpty);
      expect(ended.isSeated, isFalse);
    });
  });

  group('ChatSeat.grid', () {
    test('puts people on their seat numbers and marks speakers', () {
      final room = PartyRoom.fromJson(_roomJson());
      final grid = ChatSeat.grid(room, {'host-1', 'me'});
      expect(grid, hasLength(kPartySeatCount));
      expect(grid[0]!.isHost, isTrue);
      expect(grid[0]!.status, 'Speaking');
      // A muted person never shows as speaking.
      expect(grid[4]!.isSpeaking, isFalse);
      expect(grid[4]!.status, 'Muted');
      expect(grid.where((s) => s == null), hasLength(7));
    });
  });

  testWidgets('room list shows server rooms', (tester) async {
    final room = ChatRoom.fromParty(PartyRoom.fromJson(_roomJson()));
    ChatRoom? joined;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RoomListView(
          rooms: [room],
          onBack: () {},
          onJoin: (r) => joined = r,
          onCreate: () {},
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('Late night music'), findsOneWidget);
    await tester.tap(find.text('Late night music'));
    await tester.pump();
    expect(joined?.id, 'room-1');
  });

  testWidgets('requests panel lists everyone, and close never rejects', (tester) async {
    final rejected = <String>[];
    final accepted = <String>[];
    var closed = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: JoinRequestsPanel(
          requests: const [
            JoinRequest(userId: 'a', name: 'arun', avatar: ''),
            JoinRequest(userId: 'b', name: 'leenaraj', avatar: ''),
            JoinRequest(userId: 'c', name: 'meera', avatar: ''),
          ],
          freeSeats: 5,
          onAccept: (r) async => accepted.add(r.userId),
          onReject: (r) async => rejected.add(r.userId),
          onClose: () => closed = true,
        ),
      ),
    ));
    expect(find.text('Seat requests (3)'), findsOneWidget);
    expect(find.text('arun'), findsOneWidget);
    expect(find.text('leenaraj'), findsOneWidget);
    expect(find.text('meera'), findsOneWidget);

    // The first ✕ is the panel's close button; the rest are each row's Reject.
    await tester.tap(find.byIcon(Icons.close_rounded).at(0));
    await tester.pump();
    expect(closed, isTrue);
    expect(rejected, isEmpty);

    await tester.tap(find.text('Accept').at(1));
    await tester.pump();
    expect(accepted, ['b']);
    await tester.tap(find.byIcon(Icons.close_rounded).at(3));
    await tester.pump();
    expect(rejected, ['c']);
  });
}
