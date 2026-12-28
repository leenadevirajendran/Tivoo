import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/features/gift/gift.dart';
import 'package:tivoo/features/live_stream/domain/models/gift_item.dart' as domain;
import 'package:tivoo/features/live_stream/presentation/widgets/active_gift_animation_overlay.dart';

domain.GiftItem _gift(int i) {
  final g = GiftCatalog.virtualGifts[i];
  return domain.GiftItem(id: g.id, code: g.code, name: g.name, icon: g.icon, diamonds: g.diamonds);
}

void main() {
  testWidgets('gifts from two people both play, one after the other', (tester) async {
    final key = GlobalKey<ActiveGiftAnimationOverlayState>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ActiveGiftAnimationOverlay(key: key, child: const SizedBox.expand())),
    ));

    final played = <String>[];
    key.currentState!.playGift(_gift(0), senderName: 'Anna', onComplete: () => played.add('Anna'));
    key.currentState!.playGift(_gift(1), senderName: 'Bala', onComplete: () => played.add('Bala'));
    // Bala's gift waits instead of cutting Anna's off.
    expect(key.currentState!.queuedCount, 1);

    await tester.pump();
    await tester.pump(const Duration(seconds: 8)); // Anna's gift finishes
    expect(played, ['Anna']);
    await tester.pump(ActiveGiftAnimationOverlayState.gapBetweenGifts); // the pause
    expect(key.currentState!.queuedCount, 0);
    await tester.pump();
    await tester.pump(const Duration(seconds: 20)); // Bala's gift finishes (bigger gifts last longer)
    expect(played, ['Anna', 'Bala']);
  });

  testWidgets('the same gift from the same person waiting in line is combined', (tester) async {
    final key = GlobalKey<ActiveGiftAnimationOverlayState>();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ActiveGiftAnimationOverlay(key: key, child: const SizedBox.expand())),
    ));

    key.currentState!.playGift(_gift(0), senderName: 'Anna');
    key.currentState!.playGift(_gift(1), senderName: 'Bala');
    key.currentState!.playGift(_gift(1), senderName: 'Bala', count: 2);
    key.currentState!.playGift(_gift(1), senderName: 'Chitra');
    expect(key.currentState!.queuedCount, 2);

    key.currentState!.clear();
    expect(key.currentState!.queuedCount, 0);
    await tester.pump(const Duration(seconds: 10));
  });
}
