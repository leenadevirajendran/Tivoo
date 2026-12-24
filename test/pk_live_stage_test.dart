import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/features/pk_battle/domain/pk_battle_models.dart';
import 'package:tivoo/features/pk_battle/live/pk_live_stage.dart';

PkBattle _battle({String status = 'active', String? winner}) => PkBattle.fromJson({
      'id': 'b1',
      'status': status,
      'durationSeconds': 300,
      'secondsLeft': 125,
      'hostA': {'id': 'u_a', 'name': 'Alpha', 'username': 'alpha', 'roomId': 'ra', 'score': 300},
      'hostB': {'id': 'u_b', 'name': 'Bravo', 'username': 'bravo', 'roomId': 'rb', 'score': 700},
      'winnerId': winner,
      'isDraw': false,
      'resultEndsAt': status == 'ended' ? DateTime.now().toUtc().add(const Duration(seconds: 15)).toIso8601String() : null,
      'createdAt': '2026-12-23T10:00:00',
    });

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: SizedBox(width: 400, height: 800, child: child)));

void main() {
  testWidgets('viewer of room B sees Bravo on the left, the clock, and gifts the left side and switches to the right', (tester) async {
    PkSide? gifted;
    PkSide? switched;
    await tester.pumpWidget(_wrap(PkLiveStage(
      battle: _battle(),
      myRoomId: 'rb',
      leftVideo: const ColoredBox(color: Colors.red),
      rightVideo: const ColoredBox(color: Colors.blue),
      onSideTap: (side) => gifted = side,
      onSwitchSide: (side) => switched = side,
    )));
    expect(find.text('PK  02:05'), findsOneWidget);
    expect(find.text('End PK'), findsNothing); // viewers can't end it
    // Left = the host you're watching (Bravo): tap to gift them.
    await tester.tap(find.text('Bravo'));
    expect(gifted?.id, 'u_b');
    // Right = the opponent: tap to switch to their live.
    await tester.tap(find.text('Alpha'));
    expect(switched?.id, 'u_a');
    expect(find.textContaining('700'), findsWidgets);
    // No hint labels on the video.
    expect(find.textContaining('Tap to gift'), findsNothing);
    expect(find.textContaining('Watch'), findsNothing);
  });

  testWidgets('taps reach both sides under the live screen layers (shade + double-tap hearts)', (tester) async {
    PkSide? gifted;
    PkSide? switched;
    var hearts = 0;
    // Same layering as LiveStreamScreen: double-tap detector, video, then the dark shade on top.
    await tester.pumpWidget(_wrap(GestureDetector(
      onDoubleTap: () => hearts++,
      onTap: () {},
      behavior: HitTestBehavior.opaque,
      child: Stack(children: [
        Positioned.fill(
          child: PkLiveStage(
            battle: _battle(),
            myRoomId: 'ra',
            leftVideo: const ColoredBox(color: Colors.red),
            rightVideo: const ColoredBox(color: Colors.blue),
            onSideTap: (side) => gifted = side,
            onSwitchSide: (side) => switched = side,
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(colors: [Color(0x90000000), Colors.transparent]),
              ),
            ),
          ),
        ),
      ]),
    )));
    await tester.tap(find.text('Bravo'));
    await tester.pump(const Duration(milliseconds: 400)); // past the double-tap window
    expect(switched?.id, 'u_b');
    await tester.tap(find.text('Alpha'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(gifted?.id, 'u_a');
    expect(hearts, 0);
  });

  testWidgets('result shows WIN and LOSE, and host buttons', (tester) async {
    var closed = false;
    var rematch = false;
    await tester.pumpWidget(_wrap(PkLiveStage(
      battle: _battle(status: 'ended', winner: 'u_b'),
      myRoomId: 'ra',
      leftVideo: const SizedBox(),
      rightVideo: const SizedBox(),
      onEndEarly: () {},
      onRematch: () => rematch = true,
      onCloseResult: () => closed = true,
    )));
    expect(find.text('RESULT'), findsOneWidget);
    expect(find.text('WIN'), findsOneWidget);
    expect(find.text('LOSE'), findsOneWidget);
    expect(find.text('Bravo wins!'), findsOneWidget);
    await tester.tap(find.text('Rematch'));
    await tester.tap(find.text('Back to solo'));
    expect(rematch && closed, isTrue);
  });
}
