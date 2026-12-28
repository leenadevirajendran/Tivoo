import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/core/services/share_links.dart';

void main() {
  group('ShareLinks', () {
    test('builds tivoo.in links', () {
      expect(ShareLinks.live('r1'), 'https://tivoo.in/live/r1');
      expect(ShareLinks.room('r 2'), 'https://tivoo.in/room/r%202');
      expect(ShareLinks.reel('v1'), 'https://tivoo.in/reel/v1');
      expect(ShareLinks.profile('@anna'), 'https://tivoo.in/u/anna');
    });

    test('parses every kind of link, old ones too', () {
      ShareLinkTarget? p(String s) => ShareLinks.parse(Uri.parse(s));
      expect(p('https://tivoo.in/live/r1'), const ShareLinkTarget(ShareLinkKind.live, 'r1'));
      expect(p('https://www.tivoo.in/room/r2?x=1'), const ShareLinkTarget(ShareLinkKind.room, 'r2'));
      expect(p('https://tivoo.in/reel/v1'), const ShareLinkTarget(ShareLinkKind.reel, 'v1'));
      expect(p('https://tivoo.in/video/v1'), const ShareLinkTarget(ShareLinkKind.reel, 'v1'));
      expect(p('http://TIVOO.in/u/@anna/'), const ShareLinkTarget(ShareLinkKind.profile, 'anna'));
      expect(p('https://tivoo.in/profile/anna'), const ShareLinkTarget(ShareLinkKind.profile, 'anna'));
    });

    test('ignores other sites and incomplete links', () {
      ShareLinkTarget? p(String s) => ShareLinks.parse(Uri.parse(s));
      expect(p('https://evil.example/live/r1'), isNull);
      expect(p('https://tivoo.in/'), isNull);
      expect(p('https://tivoo.in/live'), isNull);
      expect(p('https://tivoo.in/admin/x'), isNull);
      expect(p('tivoo://live/r1'), isNull);
    });

    test('a received link waits until taken, once', () {
      DeepLinks.receive(Uri.parse('https://tivoo.in/room/abc'));
      expect(DeepLinks.take(), const ShareLinkTarget(ShareLinkKind.room, 'abc'));
      expect(DeepLinks.take(), isNull);
      DeepLinks.receive(Uri.parse('https://example.com/room/abc'));
      expect(DeepLinks.take(), isNull);
    });
  });
}
