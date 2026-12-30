import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/features/profile/presentation/widgets/profile_luxe_sections.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('share button shows and taps when onShare is given', (tester) async {
    var shared = 0;
    await tester.pumpWidget(_wrap(ProfileTopBar(onBack: () {}, onShare: () => shared++)));
    expect(find.byIcon(Icons.share_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.share_rounded));
    expect(shared, 1);
  });

  testWidgets('no share button without onShare', (tester) async {
    await tester.pumpWidget(_wrap(ProfileTopBar(onBack: () {})));
    expect(find.byIcon(Icons.share_rounded), findsNothing);
  });
}
