import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/core/constants/app_assets.dart';
import 'package:tivoo/core/services/reel_video_manager.dart';
import 'package:tivoo/core/widgets/reel_media_view.dart';
import 'package:tivoo/features/auth/presentation/screens/login_screen.dart';
import 'package:tivoo/features/gift/gift_options.dart';
import 'package:tivoo/features/home/domain/models/live_stream_card_model.dart';
import 'package:tivoo/features/home/presentation/screens/home_screen.dart';
import 'package:tivoo/features/home/presentation/widgets/home_header.dart';
import 'package:tivoo/features/home/presentation/widgets/home_reel_card.dart';
import 'package:tivoo/features/home/presentation/widgets/streamer_id_profile_sheet.dart';
import 'package:tivoo/features/live_stream/presentation/widgets/gift_bottom_sheet.dart';
import 'package:tivoo/features/onboarding/presentation/screens/splash_screen.dart';
import 'package:tivoo/features/onboarding/presentation/widgets/page_indicator.dart';
import 'package:tivoo/features/wallet/controllers/wallet_controller.dart';
import 'package:tivoo/features/wallet/models/wallet_models.dart';
import 'package:visibility_detector/visibility_detector.dart';

class _MockUiWalletController extends WalletController {
  _MockUiWalletController(WalletState initial) : super() {
    state = initial;
  }

  @override
  Future<void> fetchWallet() async {}

  @override
  Future<void> fetchPackages() async {}

  @override
  Future<void> fetchGifts() async {}

  @override
  Future<SendGiftResult> sendGift({
    required String recipientId,
    required String giftId,
    int quantity = 1,
    String? liveRoomId,
    String? pkBattleId,
  }) async {
    final nextBalance = (state.starBalance - 200).clamp(0, state.starBalance);
    state = state.copyWith(starBalance: nextBalance);
    return SendGiftResult(success: true, remainingCoins: nextBalance);
  }
}

List<GiftItem> _mockServerGifts() {
  return [
    for (var i = 0; i < GiftCatalog.allGifts.length; i++)
      GiftCatalog.fromServerJson({
        'id': 'uuid-$i',
        'code': GiftCatalog.allGifts[i].id,
        'name': GiftCatalog.allGifts[i].name,
        'category': GiftCatalog.allGifts[i].category,
        'icon': GiftCatalog.allGifts[i].icon,
        'animationUrl': GiftCatalog.allGifts[i].videoAssetPath ??
            GiftCatalog.allGifts[i].lottieAssetPath ??
            GiftCatalog.allGifts[i].imageAssetPath ??
            '',
        'coinCost': GiftCatalog.allGifts[i].diamonds,
        'diamondValue': (GiftCatalog.allGifts[i].diamonds * 0.7).round(),
        'tagline': GiftCatalog.allGifts[i].tagline,
      }),
  ];
}

void main() {
  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  testWidgets('SplashScreen smoke test - verify PageIndicator dots are removed', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: SplashScreen(),
        ),
      ),
    );
    await tester.pump();
    // Drain the 1100ms splash session check timer cleanly before teardown.
    await tester.pump(const Duration(milliseconds: 1200));

    // Verify Get Started button is present
    expect(find.text('Get Started'), findsOneWidget);

    // Verify PageIndicator dots are removed
    expect(find.byType(PageIndicator), findsNothing);
  });

  testWidgets('LoginScreen smoke test - verify uploaded logo assets and social buttons', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: LoginScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Verify Hero text
    expect(find.text('Live.'), findsOneWidget);
    expect(find.text('Stream.'), findsOneWidget);
    expect(find.text('Connect.'), findsOneWidget);
    expect(
      find.text('Join a community of amazing streamers and enjoy live moments together.'),
      findsOneWidget,
    );
    expect(find.text('Welcome Back'), findsOneWidget);
    expect(find.text('Forgot Password?'), findsOneWidget);
    expect(find.text('Sign Up'), findsOneWidget);

    // Verify social buttons with labels
    expect(find.text('Google'), findsOneWidget);
    expect(find.text('Apple'), findsOneWidget);
    expect(find.text('Facebook'), findsOneWidget);

    // Verify Image.asset for logos
    final imageFinders = find.byType(Image);
    expect(imageFinders, findsWidgets);
  });

  testWidgets('HomeScreen smoke test - verify TaalMil layout with category tabs and 2-col grid without star/gift', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: HomeScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // Old popular/discover category tabs are gone
    expect(find.text('Discover'), findsNothing);

    // Verify story row (You, Khalid, Maya, Leo) is removed
    expect(find.text('You'), findsNothing);
    expect(find.text('Khalid'), findsNothing);

    // Verify category tabs exist in HomeHeader (Live, PK Battle, Chat Room, Popular)
    expect(
      HomeHeader.categoryTabs.map((t) => t['label']),
      containsAll([
        'Live',
        'PK Battle',
        'Chat Room',
        'Popular',
      ]),
    );
    expect(find.text('Live'), findsWidgets);
    expect(find.text('PK Battle'), findsWidgets);
    expect(find.text('Chat Room'), findsWidgets);

    // Header & Hero Banner
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Go Live'), findsOneWidget);
    expect(find.text('Real People'), findsOneWidget);

    // Verify Mini Broadcasters & Weekly All-Stars banner are removed
    expect(find.text('aashi'), findsNothing);
    expect(find.text('payal'), findsNothing);
    expect(find.text('WEEKLY ALL-STARS'), findsNothing);

    // Verify Star and Gift are removed from Home Screen cards
    expect(find.text('Star'), findsNothing);
    expect(find.text('Gift'), findsNothing);
  });

  testWidgets('ReelMediaView smoke test - verify fast thumbnail preview and muted state by default', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ReelMediaView(
            videoAssetPath: AppAssets.video1,
            coverAssetPath: AppAssets.liveCard1,
            isActive: true,
          ),
        ),
      ),
    );
    await tester.pump();

    // Verify thumbnail image is rendered immediately on frame 0
    expect(find.byType(Image), findsWidgets);
    // Verify ReelVideoManager starts muted by default per Instagram Reels UX
    expect(ReelVideoManager.instance.isMuted, isTrue);
  });

  testWidgets('GiftBottomSheet smoke test - verify mock server gifts render with images and are selectable', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    GiftItem? selectedGift;
    final mockWallet = _MockUiWalletController(
      WalletState(
        starBalance: 10000,
        tCoinBalance: 0,
        transactions: const [],
        bankAccounts: const [],
        gifts: _mockServerGifts(),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          walletProvider.overrideWith((ref) => mockWallet),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: GiftBottomSheet(
              receiverId: 'host-1',
              liveRoomId: 'room-1',
              onGiftSelected: (gift) {
                selectedGift = gift;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Verify Title and Tabs
    expect(find.text('Stars'), findsOneWidget);
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Popular'), findsOneWidget);

    // Verify all custom gifts are rendered with images
    final images = find.byType(Image);
    expect(images, findsWidgets);

    // Tap the first visible gift ("Search UFO") or scroll GridView cleanly to "Flowers"
    final gridScrollable = find.descendant(
      of: find.byType(GridView),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(find.text('Flowers'), 120, scrollable: gridScrollable);
    await tester.ensureVisible(find.text('Flowers').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Flowers'), findsWidgets);
    await tester.tap(find.text('Flowers').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Verify Preview & Send button is present and triggers callback via server mock
    final sendButton = find.widgetWithText(ElevatedButton, 'Send Flowers to Host (200 ⭐)');
    expect(sendButton, findsOneWidget);
    await tester.tap(sendButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(selectedGift?.name, equals('Flowers'));
  });

  testWidgets('HomeReelCard smoke test - verify streamer name/bio are removed from live stream and tap opens StreamerIdProfileSheet', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    const testStream = LiveStreamCardModel(
      id: 'stream_1',
      userId: 'UID-928410',
      streamerName: 'Lena Rivers',
      streamerBio: 'Music & lifestyle streamer',
      viewersCount: '100M',
      diamondsCount: '24.2K',
    );

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: HomeReelCard(
              stream: testStream,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Verify creator name, bio, and ID text are NOT rendered on the live stream video overlay
    expect(find.text('Lena Rivers'), findsNothing);
    expect(find.text('Music & lifestyle streamer'), findsNothing);
    expect(find.text('UID-928410'), findsNothing);

    // Tap that person's circular avatar on the live video
    final avatarButton = find.byKey(const Key('streamer_avatar_button'));
    expect(avatarButton, findsOneWidget);
    await tester.tap(avatarButton);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    // Verify StreamerIdProfileSheet opens with creator details and action buttons
    expect(find.byType(StreamerIdProfileSheet), findsOneWidget);
    expect(find.text('Lena Rivers'), findsOneWidget);
    expect(find.text('Music & lifestyle streamer'), findsOneWidget);
    expect(find.text('Follow'), findsOneWidget);
    expect(find.text('Message'), findsOneWidget);
  });
}
