import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tivoo/features/live_stream/domain/models/live_room_models.dart';
import 'package:tivoo/features/profile/presentation/controllers/follow_controller.dart';

Map<String, dynamic> _rel({bool closeFriend = false, bool muted = false}) => {
      'userId': 'u_anna',
      'userName': 'anna',
      'status': 'following',
      'isCloseFriend': closeFriend,
      'isMuted': muted,
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'tivoo_access_token': 'jwt'}));

  test('close friend switch is saved on the server', () async {
    http.Request? sent;
    final controller = FollowController(
      null,
      MockClient((req) async {
        sent = req;
        return http.Response(jsonEncode(_rel(closeFriend: true)), 200);
      }),
    );
    final ok = await controller.toggleCloseFriend('u_anna');
    expect(ok, isTrue);
    expect(sent!.method, 'PUT');
    expect(sent!.url.path, '/api/follows/u_anna/close-friend');
    expect(jsonDecode(sent!.body), {'enabled': true});
    expect(controller.state['u_anna']!.isCloseFriend, isTrue);
  });

  test('mute switch goes back if the server refuses', () async {
    String? message;
    final controller = FollowController(
      null,
      MockClient((_) async => http.Response(jsonEncode({'detail': 'Follow them first'}), 400)),
    );
    final ok = await controller.toggleMute('u_anna', onStatusNotify: (m) => message = m);
    expect(ok, isFalse);
    expect(controller.state['u_anna']!.isMuted, isFalse);
    expect(message, 'Follow them first');
  });

  test('live viewers and mute events read the mute fields', () {
    final v = LiveViewer.fromJson({
      'userId': 'u1',
      'name': 'Anna',
      'username': 'anna',
      'isMuted': true,
      'mutedUntil': '2026-12-26T10:05:00',
    });
    expect(v.isMuted, isTrue);
    expect(v.mutedUntil, isNotNull);
    expect(v.displayName, 'anna');

    final rest = LiveMute.fromJson({'roomId': 'r', 'userId': 'u1', 'isMuted': true, 'mutedUntil': null});
    expect(rest.isMuted, isTrue);
    expect(rest.mutedUntil, isNull);
  });
}
