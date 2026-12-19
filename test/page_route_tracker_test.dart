import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/core/services/page_route_tracker.dart';

void main() {
  testWidgets('a page is covered only while another page is open above it', (tester) async {
    final tracker = PageRouteTracker.instance;
    final navigatorKey = GlobalKey<NavigatorState>();
    late Route<dynamic> home;

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: [tracker],
        home: Builder(
          builder: (context) {
            home = ModalRoute.of(context)!;
            return const SizedBox();
          },
        ),
      ),
    );
    expect(tracker.isCovered(home), isFalse);

    // A bottom sheet (comments) does not hide the reel.
    showModalBottomSheet<void>(context: navigatorKey.currentContext!, builder: (_) => const Text('sheet'));
    await tester.pumpAndSettle();
    expect(tracker.isCovered(home), isFalse);
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();

    // A full page (camera, profile viewer) does.
    navigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Text('camera')));
    await tester.pumpAndSettle();
    expect(tracker.isCovered(home), isTrue);

    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(tracker.isCovered(home), isFalse);
  });
}
