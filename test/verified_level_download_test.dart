// Verified tick, gifter level and signed reel download links: the app shows only what the
// server sends.
import 'package:flutter_test/flutter_test.dart';

import 'package:tivoo/features/home/presentation/controllers/home_controller.dart';

Map<String, dynamic> _room({bool? verified}) => {
      'id': 'r1',
      'hostId': 'h1',
      'hostUsername': 'anna',
      'status': 'live',
      'viewerCount': 3,
      'hostVerified': ?verified,
    };

void main() {
  test('live cards show a tick only when the server says the host is verified', () {
    expect(liveCardFromRoomJson(_room()).isVerified, isFalse);
    expect(liveCardFromRoomJson(_room(verified: false)).isVerified, isFalse);
    expect(liveCardFromRoomJson(_room(verified: true)).isVerified, isTrue);
  });

}
