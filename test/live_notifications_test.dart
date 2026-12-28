import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tivoo/features/activity/domain/models/activity_item_model.dart';
import 'package:tivoo/features/activity/presentation/controllers/activity_controller.dart';

Map<String, dynamic> _note(String id, {String type = 'video_like', bool read = false}) => {
      'id': id,
      'userId': 'me',
      'actorId': 'u_anna',
      'actorName': 'Anna',
      'actorUsername': 'anna',
      'actorAvatar': '',
      'notificationType': type,
      'title': 'anna liked your reel',
      'body': '',
      'data': {'videoId': 'v1'},
      'isRead': read,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };

ActivityController _controller() =>
    ActivityController(null, MockClient((_) async => http.Response('{}', 200)), false);

void main() {
  test('a follow request shows a banner but stays out of the list and the badge', () {
    final c = _controller();
    c.receiveLive(_note('fr1', type: 'follow_request'));
    expect(c.state.allActivities, isEmpty);
    expect(c.state.unreadCount, 0);
    expect(c.state.live?.type, ActivityType.followRequest);
    expect(c.state.liveId, 1);
  });

  test('a live notification goes to the top and raises the badge', () {
    final c = _controller();
    c.receiveLive(_note('n1'));
    c.receiveLive(_note('n2', type: 'new_follower'));

    expect(c.state.allActivities.map((a) => a.id), ['n2', 'n1']);
    expect(c.state.unreadCount, 2);
    expect(c.state.live!.type, ActivityType.follow);
    expect(c.state.liveId, 2);
    final like = c.state.allActivities.last;
    expect(like.type, ActivityType.like);
    expect(like.actorId, 'u_anna');
    expect(like.videoId, 'v1');
    expect(like.category, 'Likes');
  });

  test('the same notification twice is only counted once', () {
    final c = _controller();
    c.receiveLive(_note('n1'));
    c.receiveLive(_note('n1'));
    expect(c.state.allActivities, hasLength(1));
    expect(c.state.unreadCount, 1);
    expect(c.state.liveId, 1);
  });

  test('signing out clears the list', () {
    final c = _controller();
    c.receiveLive(_note('n1'));
    c.onTokenChanged(null);
    expect(c.state.allActivities, isEmpty);
    expect(c.state.unreadCount, 0);
  });

  test('a chat room invite notification carries the room to open', () {
    final c = _controller();
    c.receiveLive({..._note('n9', type: 'chat_room_invite'), 'data': {'roomId': 'r1'}});
    final item = c.state.allActivities.single;
    expect(item.type, ActivityType.roomInvite);
    expect(item.roomId, 'r1');
  });

  test('notifications are grouped Today / Yesterday / This week / This month / Earlier', () {
    final now = DateTime(2026, 12, 28, 10);
    expect(activitySection(DateTime(2026, 12, 28, 0, 5), now), 'Today');
    expect(activitySection(DateTime(2026, 12, 27, 23, 59), now), 'Yesterday');
    expect(activitySection(DateTime(2026, 12, 23), now), 'This week');
    expect(activitySection(DateTime(2026, 12, 10), now), 'This month');
    expect(activitySection(DateTime(2026, 10, 1), now), 'Earlier');
    expect(activitySection(null, now), 'Earlier');

    final c = _controller();
    c.receiveLive(_note('n1'));
    expect(c.state.allActivities.single.createdAt, isNotNull);
  });
}
