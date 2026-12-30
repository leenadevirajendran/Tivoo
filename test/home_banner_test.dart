import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/features/home/domain/models/home_banner.dart';
import 'package:tivoo/features/home/presentation/widgets/home_hero_banner.dart';

void main() {
  Future<List<(String, String)>> pump(WidgetTester tester, List<HomeBanner> banners, {int lives = 0}) async {
    final taps = <(String, String)>[];
    await tester.pumpWidget(ProviderScope(
      overrides: [homeBannersProvider.overrideWith((ref) async => banners)],
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            child: HomeHeroBanner(livesNow: lives, onLink: (t, v) => taps.add((t, v))),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump();
    return taps;
  }

  testWidgets('no admin banners: built-in slides with real numbers only', (tester) async {
    final taps = await pump(tester, const []);
    expect(find.text('Be the first to go live'), findsOneWidget);
    expect(find.text('Start a Live'), findsOneWidget);
    expect(find.textContaining('12.4K'), findsNothing);
    expect(find.textContaining('Tonight 9 PM'), findsNothing);
    await tester.tap(find.byKey(const Key('home_banner_0')));
    expect(taps, [(BannerLink.goLive, '')]);
  });

  testWidgets('lives on now: the live slide says how many and opens them', (tester) async {
    final taps = await pump(tester, const [], lives: 3);
    expect(find.text('3 live right now'), findsOneWidget);
    await tester.tap(find.byKey(const Key('home_banner_0')));
    expect(taps, [(BannerLink.live, '')]);
  });

  testWidgets('admin banners replace the built-in slides and keep their link', (tester) async {
    final taps = await pump(tester, [
      HomeBanner.fromJson(const {
        'id': 'b1',
        'imageUrl': '/media/banners/b1.jpg',
        'tag': 'DIWALI',
        'title': 'Festival',
        'highlight': 'Double Coins',
        'subtitle': '',
        'ctaText': 'Get Coins',
        'linkType': 'profile',
        'linkValue': 'u_anna',
      }),
    ]);
    expect(find.text('Festival'), findsOneWidget);
    expect(find.text('Real People'), findsNothing);
    await tester.tap(find.byKey(const Key('home_banner_0')));
    expect(taps, [(BannerLink.profile, 'u_anna')]);
  });
}
