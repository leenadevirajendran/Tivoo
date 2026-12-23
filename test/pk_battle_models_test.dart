import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/features/pk_battle/domain/pk_battle_models.dart';

Map<String, dynamic> _battle({String status = 'active', int left = 120}) => {
      'id': 'b1',
      'status': status,
      'durationSeconds': 300,
      'secondsLeft': left,
      'hostA': {
        'id': 'u_a',
        'name': 'Alpha',
        'username': 'alpha',
        'roomId': 'ra',
        'score': 40,
        'topGifters': [
          {'id': 'u_f', 'name': 'Fan', 'username': 'fan', 'avatarUrl': '', 'points': 40},
        ],
      },
      'hostB': {'id': 'u_b', 'name': 'Bravo', 'username': 'bravo', 'roomId': 'rb', 'score': 90},
      'winnerId': status == 'ended' ? 'u_b' : null,
      'isDraw': false,
      'endsAt': '2026-12-23T10:05:00',
      'resultEndsAt': status == 'ended' ? '2026-12-23T10:05:15' : null,
      'endedEarly': false,
      'createdAt': '2026-12-23T10:00:00',
    };

void main() {
  test('reads a battle from the server', () {
    final b = PkBattle.fromJson(_battle());
    expect(b.status, PkBattleStatus.active);
    expect(b.hostA.score, 40);
    expect(b.hostA.topGifters.single.points, 40);
    expect(b.hostB.topGifters, isEmpty);
    expect(b.opponentOfRoom('ra')!.id, 'u_b');
    expect(b.sideForRoom('rb')!.displayName, 'Bravo');
    expect(b.sideForRoom('zz'), isNull);
    // Server times are UTC without a zone.
    expect(b.endsAt, DateTime.utc(2026, 12, 23, 10, 5).toLocal());
  });

  test('clock counts down from the server value', () {
    final b = PkBattle.fromJson(_battle(left: 120));
    final later = b.receivedAt!.add(const Duration(seconds: 30));
    expect(b.remaining(later), const Duration(seconds: 90));
    expect(b.remaining(b.receivedAt!.add(const Duration(minutes: 5))), Duration.zero);
  });

  test('ended battle has a winner and no clock', () {
    final b = PkBattle.fromJson(_battle(status: 'ended'));
    expect(b.winner!.id, 'u_b');
    expect(b.remaining(), Duration.zero);
    expect(b.resultEndsAt, isNotNull);
  });

  test('closed invites and unknown statuses', () {
    expect(PkBattleStatus.fromId('expired').isClosedInvite, isTrue);
    expect(PkBattleStatus.fromId('pending').isClosedInvite, isFalse);
    expect(PkBattleStatus.fromId('weird'), PkBattleStatus.ended);
    final q = PkQueueResult.fromJson({'matched': true, 'queueStatus': 'matched', 'battle': _battle()});
    expect(q.battle!.id, 'b1');
  });
}
