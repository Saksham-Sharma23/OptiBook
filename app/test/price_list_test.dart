import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/data/models/bill.dart' show ItemCategory;
import 'package:optibook/data/providers.dart';

import 'support/test_app.dart';

// ☰ → Price list: the shop's usual prices, to look up at the counter.
void main() {
  Future<ProviderContainer> openFromMenu(WidgetTester tester) async {
    await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menu').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Price list'));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  }

  /// Scrolls the list until [text] is on screen (lower kinds are built as they come into view).
  Future<void> show(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
  }

  List<(String, double)> stored(ProviderContainer c) =>
      [for (final i in c.read(settingsProvider).value!.priceList) (i.name, i.price)];

  testWidgets('opens from the menu, grouped by kind', (tester) async {
    await openFromMenu(tester);
    expect(find.text('Your usual prices, to look up at the counter.'), findsOneWidget);
    expect(find.text('LENS · 3'), findsOneWidget);
    expect(find.text('Blue-cut lens'), findsOneWidget);
    expect(find.text('₹1,200'), findsWidgets);
  });

  testWidgets('adds a price, guessing its kind from the name', (tester) async {
    final c = await openFromMenu(tester);
    await tester.tap(find.text('Add price'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Item *'), 'Photochromic lens');
    await tester.enterText(find.widgetWithText(TextField, 'Price'), '2200');
    await tester.pump();
    await tester.tap(find.text('Add to price list'));
    await tester.pumpAndSettle();

    final added = c.read(settingsProvider).value!.priceList.last;
    expect((added.name, added.category, added.price), ('Photochromic lens', ItemCategory.lens, 2200.0));
    expect(find.text('LENS · 4'), findsOneWidget);
  });

  testWidgets('the same name again updates its price instead of adding a line', (tester) async {
    final c = await openFromMenu(tester);
    final before = stored(c).length;
    await tester.tap(find.text('Add price'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Item *'), 'eye test');
    await tester.enterText(find.widgetWithText(TextField, 'Price'), '150');
    await tester.pump();
    await tester.tap(find.text('Add to price list'));
    await tester.pumpAndSettle();
    expect(stored(c).length, before);
    expect(stored(c).where((e) => e.$1.toLowerCase() == 'eye test').single.$2, 150);
  });

  testWidgets('edits a price, and removes one with Undo', (tester) async {
    final c = await openFromMenu(tester);
    await show(tester, 'Lens solution');
    await tester.tap(find.text('Lens solution'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Price'), '275');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(stored(c), contains(('Lens solution', 275.0)));

    final before = stored(c);
    await show(tester, 'Lens solution');
    await tester.tap(find.text('Lens solution'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from price list'));
    await tester.pumpAndSettle();
    expect(stored(c).map((e) => e.$1), isNot(contains('Lens solution')));

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(stored(c), before);
  });
}
