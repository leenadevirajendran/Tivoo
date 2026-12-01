import 'package:flutter/material.dart';

import '../../../wallet/presentation/screens/wallet_screen.dart';

/// Delegates star purchase / wallet management to the server-backed [WalletScreen].
class PurchaseStarsSheet extends StatelessWidget {
  const PurchaseStarsSheet({super.key});

  static Future<void> show(BuildContext context) {
    return WalletScreen.push(context);
  }

  @override
  Widget build(BuildContext context) {
    return const WalletScreen();
  }
}
