// Private reels' files need the viewer's login: only our reel files get it.
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/core/network/media_auth.dart';
import 'package:tivoo/core/utils/video_source.dart';

void main() {
  tearDown(() => MediaAuth.setToken(null));

  test('only reel files on our server get the login', () {
    MediaAuth.setToken('tok');
    expect(MediaAuth.headersFor('https://api.tivoo.in/media/videos/v1/video.mp4'), {'Authorization': 'Bearer tok'});
    expect(MediaAuth.headersFor('https://api.tivoo.in/media/videos/v1/hls/master.m3u8'), {'Authorization': 'Bearer tok'});
    // Other files, other sites and look-alikes get nothing.
    expect(MediaAuth.headersFor('https://api.tivoo.in/media/profiles/u1/avatar.jpg'), isEmpty);
    expect(MediaAuth.headersFor('https://api.tivoo.in/api/videos'), isEmpty);
    expect(MediaAuth.headersFor('https://cdn.example/media/videos/v1/video.mp4'), isEmpty);
    expect(MediaAuth.headersFor('http://api.tivoo.in/media/videos/v1/video.mp4'), isEmpty);
    expect(MediaAuth.headersFor('https://api.tivoo.in.evil.com/media/videos/v1/video.mp4'), isEmpty);
  });

  test('signed out: no login is sent', () {
    MediaAuth.setToken(null);
    expect(MediaAuth.headersFor('https://api.tivoo.in/media/videos/v1/video.mp4'), isEmpty);
    MediaAuth.setToken('');
    expect(MediaAuth.headersFor('https://api.tivoo.in/media/videos/v1/video.mp4'), isEmpty);
  });

  test('the reel player sends the login for reel files', () {
    MediaAuth.setToken('tok');
    final reel = videoControllerFor('https://api.tivoo.in/media/videos/v1/video.mp4');
    expect(reel.httpHeaders, {'Authorization': 'Bearer tok'});
    final other = videoControllerFor('https://cdn.example/gift.mp4');
    expect(other.httpHeaders, isEmpty);
  });
}
