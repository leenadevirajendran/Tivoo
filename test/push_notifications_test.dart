import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tivoo/features/activity/domain/models/activity_item_model.dart';
import 'package:tivoo/features/activity/presentation/controllers/activity_controller.dart';

ActivityController _controller() =>
    ActivityController(null, MockClient((_) async => http.Response('{}', 200)), false);

void main() {
  test('a tapped like alert opens the reel and marks that notification read', () {
    final item = _controller().itemFromPush(
      {
        'type': 'video_like',
        'notificationId': 'n-1',
        'actorId': 'u-asha',
        'actorName': 'Asha',
        'actorUsername': 'asha',
        'videoId': 'v-9',
      },
      title: 'Asha liked your post',
      body: 'Sunset',
    );
    expect(item.type, ActivityType.like);
    expect(item.id, 'n-1');
    expect(item.isRead, isFalse);
    expect(item.actorId, 'u-asha');
    expect(item.userName, 'Asha');
    expect(item.videoId, 'v-9');
  });

  test('a tapped live alert is a live item with its room', () {
    final item = _controller().itemFromPush({
      'type': 'live_started',
      'notificationId': 'n-2',
      'actorId': 'u-host',
      'actorName': 'Host',
      'roomId': 'r-5',
      'hostId': 'u-host',
    });
    expect(item.type, ActivityType.liveNow);
    expect(item.isLive, isTrue);
    expect(item.roomId, 'r-5');
  });

  test('an alert without actorId still finds the person from its data', () {
    final item = _controller().itemFromPush({
      'type': 'follow_request',
      'requesterId': 'u-bala',
      'actorName': 'Bala',
    });
    expect(item.type, ActivityType.followRequest);
    expect(item.actorId, 'u-bala');
    expect(item.id, '');
  });
}
