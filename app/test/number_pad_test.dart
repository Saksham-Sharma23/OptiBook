import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

void main() {
  testWidgets('A power can be typed on the number pad', (tester) async {
    final router = await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    router.push('/prescriptions/new?customerId=c1');
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel(RegExp(r'^Right SPH')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Number pad'));
    await tester.pumpAndSettle();

    for (final k in ['1', '2', '5']) {
      await tester.tap(find.text(k).last);
      await tester.pump();
    }
    expect(find.text('= -1.25'), findsOneWidget, reason: '125 with minus selected reads as -1.25');

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('-1.25'), findsOneWidget, reason: 'the value lands in the grid');
  });
}
