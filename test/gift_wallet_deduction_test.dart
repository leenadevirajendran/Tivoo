import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/features/gift/gift.dart';
import 'package:tivoo/features/gift/realistic_3d_coin.dart';
import 'package:tivoo/features/live_stream/domain/models/gift_item.dart' as domain;
import 'package:tivoo/features/live_stream/domain/models/live_comment.dart';
import 'package:tivoo/features/live_stream/presentation/widgets/active_gift_animation_overlay.dart';
import 'package:tivoo/features/pk_battle/commands/pk_command_section.dart';
import 'package:tivoo/features/wallet/controllers/wallet_controller.dart';
import 'package:tivoo/features/wallet/models/wallet_models.dart';
import 'package:tivoo/features/wallet/presentation/screens/wallet_screen.dart';

class _MockWalletController extends WalletController {
  int fetchGiftsCalls = 0;
  String? lastReceiverId;
  String? lastGiftId;
  int? lastQuantity;
  String? lastLiveRoomId;
  String? lastPkBattleId;
  SendGiftResult Function()? nextSendResult;

  _MockWalletController(WalletState initial) : super() {
    state = initial;
  }

  @override
  Future<void> fetchWallet() async {}

  @override
  Future<void> fetchPackages() async {}

  @override
  Future<void> fetchGifts() async {
    fetchGiftsCalls++;
  }

  @override
  Future<SendGiftResult> sendGift({
    required String recipientId,
    required String giftId,
    int quantity = 1,
    String? liveRoomId,
    String? pkBattleId,
  }) async {
    lastReceiverId = recipientId;
    lastGiftId = giftId;
    lastQuantity = quantity;
    lastLiveRoomId = liveRoomId;
    lastPkBattleId = pkBattleId;

    final result = nextSendResult?.call() ??
        SendGiftResult(
          success: true,
          remainingCoins: state.starBalance - 1000,
        );
    if (result.success) {
      state = state.copyWith(starBalance: result.remainingCoins);
    }
    return result;
  }
}

void main() {
  final sampleServerGift = GiftCatalog.fromServerJson({
    'id': 'uuid-roses-1',
    'code': 'gift_ani10_roses',
    'name': 'Roses',
    'category': 'Love',
    'coinCost': 1000,
    'diamondValue': 1000,
    'icon': '🌹',
    'tagline': 'Romantic rose bouquet',
  });

  group('GiftBottomSheet server-backed integration tests', () {
    testWidgets('Shows error & Retry when server gift catalog fails (no local fallback)',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420 * 2, 900 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockController = _MockWalletController(
        const WalletState(
          starBalance: 5000,
          tCoinBalance: 0,
          transactions: [],
          bankAccounts: [],
          gifts: [],
          giftsError: 'Failed to load gifts (HTTP 500).',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [walletProvider.overrideWith((ref) => mockController)],
          child: MaterialApp(
            home: Scaffold(
              body: GiftBottomSheet(
                recipients: const ['Host'],
                receiverId: 'host-1',
                liveRoomId: 'room-1',
                onGiftSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Failed to load gifts (HTTP 500).'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Royal Crown'), findsNothing);

      final beforeCalls = mockController.fetchGiftsCalls;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(mockController.fetchGiftsCalls, greaterThan(beforeCalls));
    });

    testWidgets('Sends gift via POST /api/gifts/send and triggers animation only on success',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420 * 2, 900 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockController = _MockWalletController(
        WalletState(
          starBalance: 10000,
          tCoinBalance: 0,
          transactions: const [],
          bankAccounts: const [],
          gifts: [sampleServerGift],
        ),
      )..nextSendResult = () => const SendGiftResult(success: true, remainingCoins: 9000);

      GiftItem? sentGift;
      int? sentQuantity;
      String? sentRecipient;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [walletProvider.overrideWith((ref) => mockController)],
          child: MaterialApp(
            home: Scaffold(
              body: GiftBottomSheet(
                recipients: const ['Host Neha'],
                initialRecipient: 'Host Neha',
                receiverId: 'host-neha-id',
                liveRoomId: 'room-42',
                pkBattleId: 'pk-99',
                dismissOnSend: false,
                onGiftWithRecipientSelected: (gift, quantity, recipient) {
                  sentGift = gift;
                  sentQuantity = quantity;
                  sentRecipient = recipient;
                },
                onGiftSelected: (gift) => sentGift = gift,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('10,000'), findsWidgets);

      await tester.tap(find.text('Roses').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final sendButton = find.widgetWithText(ElevatedButton, 'Send Roses to Host (1,000 ⭐)');
      expect(sendButton, findsOneWidget);
      await tester.tap(sendButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(mockController.lastReceiverId, 'host-neha-id');
      expect(mockController.lastGiftId, 'uuid-roses-1');
      expect(mockController.lastQuantity, 1);
      expect(mockController.lastLiveRoomId, 'room-42');
      expect(mockController.lastPkBattleId, 'pk-99');

      expect(sentGift?.code, 'gift_ani10_roses');
      expect(sentQuantity, 1);
      expect(sentRecipient, 'Host Neha');
      expect(mockController.state.starBalance, 9000);
      expect(find.textContaining('9,000 ⭐'), findsWidgets);
    });

    testWidgets('Shows Recharge dialog and no animation when server rejects for insufficient coins',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420 * 2, 900 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockController = _MockWalletController(
        WalletState(
          starBalance: 5000,
          tCoinBalance: 0,
          transactions: const [],
          bankAccounts: const [],
          gifts: [sampleServerGift],
        ),
      )..nextSendResult = () => const SendGiftResult(
            success: false,
            errorMessage: 'Insufficient coins',
          );

      bool animationTriggered = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [walletProvider.overrideWith((ref) => mockController)],
          child: MaterialApp(
            home: Scaffold(
              body: GiftBottomSheet(
                recipients: const ['Host'],
                receiverId: 'host-1',
                liveRoomId: 'room-1',
                dismissOnSend: false,
                onGiftSelected: (_) => animationTriggered = true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('Roses').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.widgetWithText(ElevatedButton, 'Send Roses to Host (1,000 ⭐)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(animationTriggered, isFalse);
      expect(find.text('Recharge Required'), findsOneWidget);
      expect(find.text('Recharge ⭐'), findsOneWidget);
    });

    testWidgets('Shows Recharge Required dialog immediately when balance < gift cost',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420 * 2, 900 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockController = _MockWalletController(
        WalletState(
          starBalance: 10,
          tCoinBalance: 0,
          transactions: const [],
          bankAccounts: const [],
          gifts: [sampleServerGift],
        ),
      );

      bool animationTriggered = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [walletProvider.overrideWith((ref) => mockController)],
          child: MaterialApp(
            home: Scaffold(
              body: GiftBottomSheet(
                recipients: const ['Host'],
                receiverId: 'host-1',
                onGiftSelected: (_) => animationTriggered = true,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('Roses').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final rechargeButton = find.widgetWithText(ElevatedButton, 'Recharge Stars (Need 1,000 ⭐)');
      expect(rechargeButton, findsOneWidget);
      await tester.tap(rechargeButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(animationTriggered, isFalse);
      expect(find.text('Recharge Required'), findsOneWidget);
      expect(find.text('Recharge ⭐'), findsOneWidget);
    });

    testWidgets('GiftBalanceDetailsDialog displays gift details, deducted stars, and remaining balance',
        (WidgetTester tester) async {
      final mockController = _MockWalletController(
        const WalletState(
          starBalance: 900000,
          tCoinBalance: 0,
          transactions: [],
          bankAccounts: [],
        ),
      );

      final gift = GiftCatalog.virtualGifts.first;
      bool sendMoreTapped = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [walletProvider.overrideWith((ref) => mockController)],
          child: MaterialApp(
            home: Scaffold(
              body: GiftBalanceDetailsDialog(
                gift: gift,
                quantity: 2,
                recipient: 'Neha',
                deductedStars: 100000,
                onSendMore: () {
                  sendMoreTapped = true;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Gift Delivered!'), findsOneWidget);
      expect(find.text('${gift.name} x2'), findsOneWidget);
      expect(find.text('Sent to Neha'), findsOneWidget);
      expect(find.text('-100,000 ⭐'), findsOneWidget);
      expect(find.text('900,000 ⭐'), findsOneWidget);

      await tester.tap(find.text('Send More Gifts'));
      await tester.pump();
      expect(sendMoreTapped, isTrue);
    });

    testWidgets('ActiveGiftAnimationOverlay executes onComplete callback on animation finish',
        (WidgetTester tester) async {
      final overlayKey = GlobalKey<ActiveGiftAnimationOverlayState>();
      bool completed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ActiveGiftAnimationOverlay(
              key: overlayKey,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pump();

      final gift = GiftCatalog.virtualGifts.first;
      overlayKey.currentState?.playGift(
        domain.GiftItem(
          id: gift.id,
          code: gift.code,
          name: gift.name,
          icon: gift.icon,
          diamonds: gift.diamonds,
        ),
        senderName: 'You',
        count: 1,
        recipient: 'Neha',
        onComplete: () {
          completed = true;
        },
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 8000));

      expect(completed, isTrue);
    });

    testWidgets('PkCommandList triggers onUserTap when commenter avatar or username is tapped',
        (WidgetTester tester) async {
      LiveComment? tappedComment;
      final comment = LiveComment(
        id: 'c1',
        userName: 'Vikram',
        message: 'Let us go team! 🔥',
        timestamp: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 300,
              child: PkCommandList(
                comments: [comment],
                controller: ScrollController(),
                onLiveTap: () {},
                onUserTap: (c) {
                  tappedComment = c;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Vikram'), findsOneWidget);
      await tester.tap(find.text('Vikram'));
      await tester.pump();

      expect(tappedComment?.userName, 'Vikram');
    });

    testWidgets('Tapping Top Up navigates to WalletScreen', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420 * 2, 900 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final mockController = _MockWalletController(
        WalletState(
          starBalance: 5000,
          tCoinBalance: 0,
          transactions: const [],
          bankAccounts: const [],
          gifts: [sampleServerGift],
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [walletProvider.overrideWith((ref) => mockController)],
          child: MaterialApp(
            home: Scaffold(
              body: GiftBottomSheet(
                recipients: const ['Host'],
                receiverId: 'host-1',
                onGiftSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('Top Up'));
      await tester.pumpAndSettle();

      expect(find.byType(WalletScreen), findsOneWidget);
    });
  });

  group('Realistic3DCoin Tests', () {
    testWidgets('Realistic3DCoin renders CustomPaint cleanly', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: Realistic3DCoin(size: 48),
            ),
          ),
        ),
      );
      expect(find.byType(Realistic3DCoin), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);
    });
  });
}
