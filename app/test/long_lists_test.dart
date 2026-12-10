// M6 and M7: long lists build only the rows on screen, and rows that scroll back
// into view don't animate in again.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/core/motion.dart';
import 'package:optibook/data/models/customer.dart';
import 'package:optibook/data/providers.dart';

import 'support/test_app.dart';

void main() {
  testWidgets('the Customers list builds only the rows on screen', (tester) async {
    final router = await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    final app = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    final repo = app.read(customerRepositoryProvider);
    for (var i = 0; i < 40; i++) {
      await repo.save(
        Customer(
          id: '',
          name: 'Zz Test ${i.toString().padLeft(2, '0')}',
          mobile: '50000000$i',
          createdAt: DateTime(2026),
        ),
      );
    }
    router.go('/customers');
    await tester.pumpAndSettle();

    expect(find.text('Zz Test 39'), findsNothing, reason: 'far below the screen, so not built yet');
    await tester.scrollUntilVisible(find.text('Zz Test 39'), 400, scrollable: find.byType(Scrollable).first);
    expect(find.text('Zz Test 39'), findsOneWidget);
  });

  testWidgets('a row built after scrolling appears at once, without the entrance animation', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ListView.builder(
          itemCount: 100,
          itemBuilder: (_, i) => FadeSlideIn(
            index: i % 5,
            child: SizedBox(height: 80, child: Text('Row $i')),
          ),
        ),
      ),
    );
    await tester.pump();
    Opacity opacityOf(String text) =>
        tester.widget<Opacity>(find.ancestor(of: find.text(text), matching: find.byType(Opacity)).first);
    expect(opacityOf('Row 1').opacity, lessThan(1), reason: 'the first screen animates in');
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pump();
    final row = find.textContaining(RegExp(r'^Row [3-4]\d$')).first;
    expect(opacityOf((tester.widget<Text>(row)).data!).opacity, 1);
  });
}
