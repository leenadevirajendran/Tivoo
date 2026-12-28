import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tivoo/core/widgets/tivoo_toast.dart';

void main() {
  testWidgets('new messages update the banner but it still hides on time', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));

    void show(String title) => TivooToast.show(ctx,
        title: title, duration: const Duration(seconds: 3), tag: 'incoming_message');

    show('1 new message');
    await tester.pump(const Duration(seconds: 2));
    show('2 new messages');
    await tester.pump();
    expect(find.text('2 new messages'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(find.text('2 new messages'), findsNothing);

    // A fresh banner later gets its full time again.
    show('3 new messages');
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('3 new messages'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1, milliseconds: 100));
    expect(find.text('3 new messages'), findsNothing);
  });
}
