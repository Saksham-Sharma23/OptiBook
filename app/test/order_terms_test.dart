import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/widgets/clarity_page.dart' show ClaritySwitchRow;

import 'support/test_app.dart';

// T-004: the shop's terms start switched off on a new order (FR-ORD-10).
const returns = 'Goods once sold will not be returned or exchanged.';
const delivery = 'Delivery within 3-5 working days.';

void main() {
  Future<ProviderContainer> open(WidgetTester tester, String path) async {
    final router = await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    router.push(path);
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  }

  Finder term(String text) => find.widgetWithText(ClaritySwitchRow, text);

  Future<void> scrollToTerms(WidgetTester tester) async {
    // The form builds as it scrolls, so scroll until the last term exists.
    await tester.dragUntilVisible(term(delivery), find.byType(CustomScrollView).last, const Offset(0, -300));
    await tester.pumpAndSettle();
  }

  bool isOn(WidgetTester tester, String text) => tester.widget<ClaritySwitchRow>(term(text)).value;

  Future<Bill> savedFor(WidgetTester tester, ProviderContainer c, String name) async {
    final all = (await tester.runAsync(() => c.read(billRepositoryProvider).watchRecent().first))!;
    return all.firstWhere((b) => b.customerName == name);
  }

  Future<void> newOrderFor(WidgetTester tester, String name) async {
    await tester.enterText(find.widgetWithText(TextField, 'Customer name *'), name);
    await tester.pumpAndSettle();
    await scrollToTerms(tester);
  }

  testWidgets('a new order starts with every term off and saves none', (tester) async {
    final c = await open(tester, '/bills/new');
    await newOrderFor(tester, 'Walk-in Kumar');
    expect(isOn(tester, returns), isFalse);
    expect(isOn(tester, delivery), isFalse);

    await tester.tap(find.text('Save order'));
    await tester.pumpAndSettle();
    expect((await savedFor(tester, c, 'Walk-in Kumar')).terms, isEmpty);
  });

  testWidgets('a term switched on is saved with the order, the other is not', (tester) async {
    final c = await open(tester, '/bills/new');
    await newOrderFor(tester, 'Walk-in Sharma');
    await tester.tap(find.descendant(of: term(delivery), matching: find.byType(Switch)));
    await tester.pumpAndSettle();
    expect(isOn(tester, delivery), isTrue);
    expect(isOn(tester, returns), isFalse);

    await tester.tap(find.text('Save order'));
    await tester.pumpAndSettle();
    expect((await savedFor(tester, c, 'Walk-in Sharma')).terms, [delivery]);
  });

  // Ramesh's INV-0002 was saved with both of the shop's terms.
  testWidgets('editing a saved order keeps the terms it was saved with', (tester) async {
    await open(tester, '/bills/b2/edit');
    await scrollToTerms(tester);
    expect(isOn(tester, returns), isTrue);
    expect(isOn(tester, delivery), isTrue);
  });
}
