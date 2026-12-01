import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/features/live_stream/presentation/widgets/purchase_stars_sheet.dart';
import 'package:tivoo/features/live_stream/presentation/widgets/star_up_bottom_sheet.dart';
import 'package:tivoo/features/wallet/controllers/wallet_controller.dart';
import 'package:tivoo/features/wallet/models/wallet_models.dart';
import 'package:tivoo/features/wallet/presentation/screens/wallet_screen.dart';

class _TestWalletController extends WalletController {
  _TestWalletController(WalletState initial) : super() {
    state = initial;
  }

  @override
  Future<void> fetchWallet() async {}

  @override
  Future<void> fetchPackages() async {}

  @override
  Future<void> fetchGifts() async {}
}

void main() {
  group('StarUpBottomSheet widget tests', () {
    testWidgets('StarUpBottomSheet renders stars and balance from walletProvider',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420 * 2, 900 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final fakeController = _TestWalletController(
        const WalletState(
          starBalance: 5000,
          tCoinBalance: 200,
          transactions: [],
          bankAccounts: [],
          packages: WalletController.defaultPackages,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            walletProvider.overrideWith((ref) => fakeController),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: StarUpBottomSheet(
                streamerName: 'Elena',
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      expect(find.text('x1'), findsOneWidget);
      expect(find.text('x2'), findsOneWidget);
      expect(find.text('5,000'), findsOneWidget);
      expect(find.text('StarUp'), findsOneWidget);
    });

    testWidgets('Tapping x1 triggers onSendStars without mutating wallet balance locally',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420 * 2, 900 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int? sentStars;
      final fakeController = _TestWalletController(
        const WalletState(
          starBalance: 5000,
          tCoinBalance: 0,
          transactions: [],
          bankAccounts: [],
          packages: WalletController.defaultPackages,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            walletProvider.overrideWith((ref) => fakeController),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: StarUpBottomSheet(
                streamerName: 'Elena',
                onSendStars: (m) => sentStars = m,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('x1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(sentStars, 1);
      expect(fakeController.state.starBalance, 5000);
    });
  });

  group('PurchaseStarsSheet widget tests', () {
    testWidgets('PurchaseStarsSheet delegates to server-backed WalletScreen',
        (WidgetTester tester) async {
      final fakeController = _TestWalletController(
        const WalletState(
          starBalance: 2500,
          tCoinBalance: 100,
          transactions: [],
          bankAccounts: [],
          packages: WalletController.defaultPackages,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            walletProvider.overrideWith((ref) => fakeController),
          ],
          child: const MaterialApp(
            home: PurchaseStarsSheet(),
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(WalletScreen), findsOneWidget);
      expect(find.textContaining('2,500'), findsWidgets);
    });
  });
}
