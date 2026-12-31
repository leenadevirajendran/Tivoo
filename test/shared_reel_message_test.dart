import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/features/messages/domain/models/chat_message.dart';

void main() {
  test('reads a shared reel and makes server paths absolute', () {
    final reel = SharedReel.fromJson(
      {
        'videoId': 'v1',
        'thumbnailUrl': '/media/v1.jpg',
        'caption': 'Snow trek',
        'authorId': 'u1',
        'authorName': 'Leena Raj',
        'authorUsername': 'leenaraj',
        'authorAvatar': 'https://cdn.example/a.jpg',
      },
      baseUrl: 'https://api.tivoo.in',
    );

    expect(reel, isNotNull);
    expect(reel!.videoId, 'v1');
    expect(reel.thumbnailUrl, 'https://api.tivoo.in/media/v1.jpg');
    expect(reel.authorAvatar, 'https://cdn.example/a.jpg');
    expect(reel.authorUsername, 'leenaraj');
  });

  test('a reel the viewer may not watch has no preview', () {
    expect(SharedReel.fromJson(null), isNull);
    expect(SharedReel.fromJson({'videoId': ''}), isNull);
    expect(SharedReel.fromJson({'thumbnailUrl': '/x.jpg'}), isNull);
  });

  test('missing thumbnail stays null instead of an empty URL', () {
    final reel = SharedReel.fromJson({'videoId': 'v2', 'thumbnailUrl': ''});
    expect(reel!.thumbnailUrl, isNull);
  });
}
