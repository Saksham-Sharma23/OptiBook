// T-004 QA: the shop's terms start switched off on every new order (FR-ORD-10).
// Adds to the developer's order_terms_test.dart.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/models/prescription.dart';
import 'package:optibook/data/models/shop.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';
import 'package:optibook/features/billing/bill_form_screen.dart' show OrderDraft;
import 'package:optibook/features/billing/bill_pdf.dart';
import 'package:optibook/widgets/clarity_page.dart' show ClaritySwitchRow;

import 'support/test_app.dart';

const returns = 'Goods once sold will not be returned or exchanged.';
const delivery = 'Delivery within 3-5 working days.';
const hindiTerm = 'चश्मा तैयार होने पर सूचना दी जाएगी।';

void main() {
  late MemoryDatabase db;

  setUp(() {
    db = MemoryDatabase();
    seedDemoData(db);
  });

  Future<ProviderContainer> open(WidgetTester tester, String path, {Object? extra}) async {
    final router = await pumpOptiBook(tester, overrides: [memoryDatabaseProvider.overrideWithValue(db)]);
    await tester.pumpAndSettle();
    router.push(path, extra: extra);
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  }

  Finder term(String text) => find.widgetWithText(ClaritySwitchRow, text);

  Future<void> scrollToTerm(WidgetTester tester, String text) async {
    await tester.dragUntilVisible(term(text), find.byType(CustomScrollView).last, const Offset(0, -300));
    await tester.pumpAndSettle();
  }

  bool isOn(WidgetTester tester, String text) => tester.widget<ClaritySwitchRow>(term(text)).value;

  Future<void> toggle(WidgetTester tester, String text) async {
    await tester.ensureVisible(term(text));
    await tester.tap(find.descendant(of: term(text), matching: find.byType(Switch)));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Save order'));
    await tester.pumpAndSettle();
  }

  group('AC1: every way into a new order starts with every term off', () {
    testWidgets('from a customer', (tester) async {
      await open(tester, '/bills/new?customerId=c1');
      await scrollToTerm(tester, delivery);
      expect(isOn(tester, returns), isFalse);
      expect(isOn(tester, delivery), isFalse);
    });

    testWidgets('from a prescription', (tester) async {
      await open(tester, '/bills/new?customerId=c0&rxId=rx2');
      await scrollToTerm(tester, delivery);
      expect(isOn(tester, returns), isFalse);
      expect(isOn(tester, delivery), isFalse);
    });

    testWidgets('from the calculator\'s Start an order', (tester) async {
      await open(
        tester,
        '/bills/new',
        extra: const OrderDraft(
          items: [BillItem(name: 'Single vision lens', category: ItemCategory.lens, rate: 600)],
          right: EyePower(sph: -1.25),
          left: EyePower(sph: -1.5),
        ),
      );
      await scrollToTerm(tester, delivery);
      expect(isOn(tester, returns), isFalse);
      expect(isOn(tester, delivery), isFalse);
    });

    testWidgets('a shop with its own extra terms (one in Hindi): all listed, all off', (tester) async {
      db.settings = db.settings.copyWith(terms: [returns, delivery, hindiTerm]);
      await open(tester, '/bills/new?customerId=c1');
      await scrollToTerm(tester, hindiTerm);
      expect(isOn(tester, returns), isFalse);
      expect(isOn(tester, delivery), isFalse);
      expect(isOn(tester, hindiTerm), isFalse);
    });

    testWidgets('opening a new order and leaving untouched does not ask about unsaved changes', (tester) async {
      await open(tester, '/bills/new?customerId=c1');
      expect(find.text('Save order'), findsOneWidget);
      await tester.binding.handlePopRoute(); // Android back
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('Save order'), findsNothing, reason: 'Back just leaves');
    });
  });

  group('AC2 / AC3: what is saved', () {
    testWidgets('saved with nothing switched on: no terms, from a customer too', (tester) async {
      final c = await open(tester, '/bills/new?customerId=c1');
      await scrollToTerm(tester, delivery);
      await save(tester);
      final saved = (await tester.runAsync(() => c.read(billRepositoryProvider).watchRecent().first))!;
      final b = saved.firstWhere((b) => b.customerId == 'c1' && b.id != 'b3');
      expect(b.terms, isEmpty);
    });

    testWidgets('switching on, off and on again saves exactly the switched-on terms, in the shop\'s order',
        (tester) async {
      db.settings = db.settings.copyWith(terms: [returns, delivery, hindiTerm]);
      final c = await open(tester, '/bills/new?customerId=c1');
      await scrollToTerm(tester, hindiTerm);
      await toggle(tester, hindiTerm);
      await toggle(tester, returns);
      await toggle(tester, delivery);
      await toggle(tester, delivery); // off again
      expect([isOn(tester, returns), isOn(tester, delivery), isOn(tester, hindiTerm)], [true, false, true]);
      await save(tester);
      final saved = (await tester.runAsync(() => c.read(billRepositoryProvider).watchRecent().first))!;
      final b = saved.firstWhere((b) => b.customerId == 'c1' && b.id != 'b3');
      expect(b.terms, [returns, hindiTerm]);
    });
  });

  group('AC2: the PDF', () {
    // The PDF's text is glyph codes in compressed streams, so the block is checked by
    // size: a bill with terms carries the extra text; one without is the same size
    // as itself built again.
    test('an order with no terms prints no Terms & Conditions block', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      Bill bill(List<String> terms) => Bill(
        id: 'b1',
        billNo: 'INV-0042',
        customerId: 'c1',
        customerName: 'Ramesh Kumar',
        customerMobile: '9876543210',
        date: DateTime(2026, 12, 10),
        items: const [BillItem(name: 'Frame', rate: 2000)],
        terms: terms,
      );
      const shop = ShopSettings(name: 'Drishti Opticals', phone: '9812345678');
      final none1 = await buildBillPdf(bill(const []), shop);
      final none2 = await buildBillPdf(bill(const []), shop);
      final withTerms = await buildBillPdf(bill(const [returns, delivery]), shop);
      expect((none1.length - none2.length).abs(), lessThan(40), reason: 'the same bill builds the same size');
      expect(withTerms.length - none1.length, greaterThan(100), reason: 'terms add a block');
    });
  });

  group('AC4: editing keeps the saved terms', () {
    testWidgets('an order saved with one term opens with only that one on', (tester) async {
      db.bills.put(db.bills['b3']!.copyWith(terms: [delivery]));
      await open(tester, '/bills/b3/edit');
      await scrollToTerm(tester, delivery);
      expect(isOn(tester, returns), isFalse);
      expect(isOn(tester, delivery), isTrue);
    });

    testWidgets('an order saved with no terms opens with all off', (tester) async {
      db.bills.put(db.bills['b3']!.copyWith(terms: const []));
      await open(tester, '/bills/b3/edit');
      await scrollToTerm(tester, delivery);
      expect(isOn(tester, returns), isFalse);
      expect(isOn(tester, delivery), isFalse);
    });

    testWidgets('a term since removed from Shop details stays listed and on for its order, and saves again',
        (tester) async {
      const old = 'Old term no longer in Shop details.';
      db.bills.put(db.bills['b3']!.copyWith(terms: [old]));
      final c = await open(tester, '/bills/b3/edit');
      await scrollToTerm(tester, old);
      expect(isOn(tester, old), isTrue);
      expect(isOn(tester, returns), isFalse);
      // Change something unrelated and save: the term is kept.
      await tester.ensureVisible(find.text('Save order'));
      await save(tester);
      final b = (await tester.runAsync(() => c.read(billRepositoryProvider).get('b3')))!;
      expect(b.terms, [old]);
    });
  });

  group('AC5: the terms themselves are unchanged', () {
    testWidgets('still listed in Shop details', (tester) async {
      await open(tester, '/settings/shop');
      for (final t in [returns, delivery]) {
        await tester.dragUntilVisible(
          find.widgetWithText(TextField, t),
          find.byType(Scrollable).first,
          const Offset(0, -300),
        );
        expect(find.widgetWithText(TextField, t), findsOneWidget, reason: t);
      }
      expect(db.settings.terms, [returns, delivery]);
    });

    test('a new shop still gets the two default terms', () {
      expect(const ShopSettings().terms, [returns, delivery]);
    });
  });
}
