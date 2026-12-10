import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/core/router.dart' show routerProvider;
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/models/prescription.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/features/billing/bill_form_screen.dart' show guessCategory;
import 'package:optibook/features/orders/orders_screen.dart';

import 'support/test_app.dart';

// Orders: a customer orders spectacles, the shop tracks the job, delivers it,
// and the same record is the bill.
void main() {
  group('when an order is due', () {
    final now = DateTime(2026, 12, 10, 15);
    Bill order(DateTime? due, [OrderStatus status = OrderStatus.inLab]) => Bill(
      id: 'b',
      billNo: 'INV-0001',
      customerId: 'c',
      customerName: 'Anita',
      customerMobile: '',
      date: DateTime(2026, 12, 1),
      status: status,
      deliveryDate: due,
    );
    String? text(DateTime? due) => orderDue(order(due), now: now)?.text;

    test('counts whole days, whatever the time', () {
      expect(text(DateTime(2026, 12, 8)), 'Late by 2 days');
      expect(orderDue(order(DateTime(2026, 12, 9, 23)), now: now)!.late, isTrue);
      expect(text(DateTime(2026, 12, 9)), 'Late by 1 day');
      expect(text(DateTime(2026, 12, 10, 9)), 'Due today', reason: 'earlier in the day is still today');
      expect(text(DateTime(2026, 12, 11)), 'Due tomorrow');
      expect(text(DateTime(2026, 12, 12)), 'Due Sat 12 Dec');
      expect(text(DateTime(2026, 12, 25)), 'Due 25 Dec');
      expect(text(null), 'No delivery date');
    });

    test('a ready order waits for the customer; it isn’t late', () {
      final ready = orderDue(order(DateTime(2026, 11, 24), OrderStatus.ready), now: now)!;
      expect(ready.text, 'Waiting since 24 Nov');
      expect(ready.late, isFalse);
      expect(orderDue(order(DateTime(2026, 12, 12), OrderStatus.ready), now: now)!.text, 'Pick-up Sat 12 Dec');
    });

    test('says nothing once delivered', () {
      expect(orderDue(order(DateTime(2026, 12, 8), OrderStatus.delivered), now: now), isNull);
    });
  });

  group('the Orders tab', () {
    testWidgets('replaces Prescriptions in the bar; prescriptions are in the menu', (tester) async {
      await pumpOptiBook(tester);
      await tester.pumpAndSettle();
      final bar = find.byType(NavigationBar);
      expect(find.descendant(of: bar, matching: find.text('Orders')), findsOneWidget);
      expect(find.descendant(of: bar, matching: find.text('Prescriptions')), findsNothing);

      await tester.tap(find.descendant(of: bar, matching: find.text('Orders')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('New order'), findsOneWidget);
      // The chips scroll sideways; the first ones are on screen.
      // Open filters carry their count, e.g. "Active · 3".
      for (final chip in ['Active', 'In progress']) {
        expect(find.textContaining(chip), findsWidgets);
      }

      await tester.tap(find.byTooltip('Menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Prescriptions'));
      await tester.pumpAndSettle();
      expect(find.textContaining('RX-0005'), findsOneWidget);
    });
  });

  group('a new order', () {
    Future<ProviderContainer> open(WidgetTester tester, String path) async {
      final router = await pumpOptiBook(tester);
      await tester.pumpAndSettle();
      router.push(path);
      await tester.pumpAndSettle();
      return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    }

    Future<void> addFrame(WidgetTester tester) async {
      // The form builds as it scrolls, so scroll until the button exists.
      final add = find.text('Add frame, lens or service');
      await tester.dragUntilVisible(add, find.byType(CustomScrollView).last, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Frame').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Price'), '1500');
      await tester.tap(find.widgetWithText(FilledButton, 'Add item'));
      await tester.pumpAndSettle();
    }

    // Read straight from the demo database on the real clock: a stream read can
    // stall under the widget test's simulated one.
    Future<Bill> latestOrderOf(WidgetTester tester, ProviderContainer c, String customerId) async =>
        (await tester.runAsync(() => c.read(billRepositoryProvider).watchForCustomer(customerId).first))!.first;

    Future<List<Prescription>> rxsOf(WidgetTester tester, ProviderContainer c, String customerId) async =>
        (await tester.runAsync(() => c.read(prescriptionRepositoryProvider).watchForCustomer(customerId).first))!;

    testWidgets('uses the customer’s latest prescription unless told otherwise', (tester) async {
      final c = await open(tester, '/bills/new?customerId=c0');
      expect(find.text('New order'), findsOneWidget);
      expect(find.text('Saved Rx'), findsOneWidget);
      expect(find.textContaining('RX-0002'), findsOneWidget, reason: 'the newer of Ramesh’s two');

      await addFrame(tester);
      await tester.tap(find.text('Save order'));
      await tester.pumpAndSettle();
      final saved = await latestOrderOf(tester, c, 'c0');
      expect(saved.prescriptionId, 'rx2');
      expect(saved.items.single.name, 'Frame');
      expect(find.text('EYE POWER'), findsOneWidget, reason: 'the order page shows the power it is made to');
    });

    testWidgets('a power typed in is saved as a prescription and linked', (tester) async {
      // Rahul has no saved prescription, so the form asks for the power.
      final c = await open(tester, '/bills/new?customerId=c4');
      expect(find.text('Saved Rx'), findsNothing);
      await addFrame(tester);

      final sph = find.bySemanticsLabel(RegExp(r'^Right SPH'));
      await tester.dragUntilVisible(sph, find.byType(CustomScrollView).last, const Offset(0, 300));
      await tester.pumpAndSettle();
      await tester.tap(sph);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Number pad'));
      await tester.pumpAndSettle();
      for (final k in ['1', '2', '5']) {
        await tester.tap(find.text(k).last);
        await tester.pump();
      }
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save order'));
      await tester.pumpAndSettle();
      final rxs = await rxsOf(tester, c, 'c4');
      expect(rxs, hasLength(1));
      expect(rxs.single.right.sph, -1.25);
      expect((await latestOrderOf(tester, c, 'c4')).prescriptionId, rxs.single.id);
    });

    testWidgets('needs only a name: no items, price or power yet', (tester) async {
      final c = await open(tester, '/bills/new');
      await tester.enterText(find.widgetWithText(TextField, 'Customer name *'), 'Walk-in Kumar');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Age, sex and address'));
      await tester.pumpAndSettle();
      expect(find.text('DOB'), findsOneWidget, reason: 'every field is there; none but the name is required');
      await tester.tap(find.text('Save order'));
      await tester.pumpAndSettle();
      final repo = c.read(billRepositoryProvider);
      final all = (await tester.runAsync(() => repo.watchRecent().first))!;
      final saved = all.firstWhere((b) => b.customerName == 'Walk-in Kumar');
      expect(saved.items, isEmpty);
      expect(saved.prescriptionId, isNull, reason: 'an empty power grid saves no prescription');
      expect(saved.paymentLabel, 'No price yet');
    });

    testWidgets('an item can be added before its price is known', (tester) async {
      final c = await open(tester, '/bills/new?customerId=c4');
      final add = find.text('Add frame, lens or service');
      await tester.dragUntilVisible(add, find.byType(CustomScrollView).last, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Item name *'), 'Ray-Ban aviator sunglasses');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Add item'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save order'));
      await tester.pumpAndSettle();
      final item = (await latestOrderOf(tester, c, 'c4')).items.single;
      expect(item.rate, 0);
      expect(item.category, ItemCategory.sunglasses, reason: 'guessed from the name; no category to pick');
    });

    testWidgets('a new power can have a photo of the slip, like a prescription', (tester) async {
      await open(tester, '/bills/new?customerId=c4');
      final photo = find.text('Prescription photo');
      await tester.dragUntilVisible(photo, find.byType(CustomScrollView).last, const Offset(0, -300));
      expect(photo, findsOneWidget);
    });

    testWidgets('can be just an amount, with no items', (tester) async {
      final c = await open(tester, '/bills/new?customerId=c4');
      await tester.enterText(find.widgetWithText(TextField, 'Amount'), '2500');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save order'));
      await tester.pumpAndSettle();
      final saved = await latestOrderOf(tester, c, 'c4');
      expect(saved.total, 2500);
      expect(saved.items.single.name, 'Spectacles', reason: 'one line on the bill');

      // Editing it brings the amount back into its row, not as an item.
      c.read(routerProvider).push('/bills/${saved.id}/edit');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '2500'), findsOneWidget);
      expect(find.text('from items'), findsNothing);
    });

    testWidgets('“Not needed” saves without a prescription', (tester) async {
      final c = await open(tester, '/bills/new?customerId=c4');
      await tester.tap(find.text('Not needed'));
      await tester.pumpAndSettle();
      await addFrame(tester);
      await tester.tap(find.text('Save order'));
      await tester.pumpAndSettle();
      expect((await latestOrderOf(tester, c, 'c4')).prescriptionId, isNull);
      expect(await rxsOf(tester, c, 'c4'), isEmpty);
    });
  });

  group('bills', () {
    Bill order(OrderStatus status, {double paid = 0}) => Bill(
      id: 'b',
      billNo: 'INV-0001',
      customerId: 'c',
      customerName: 'Anita',
      customerMobile: '',
      date: DateTime(2026, 12, 1),
      status: status,
      items: const [BillItem(name: 'Frame', rate: 2000)],
      payments: [if (paid > 0) Payment(amount: paid, date: DateTime(2026, 12, 1))],
    );

    test('only a delivered order can owe money; before that it’s paid at pick-up', () {
      expect(order(OrderStatus.ready, paid: 500).hasDue, isTrue);
      expect(order(OrderStatus.ready, paid: 500).isDue, isFalse);
      expect(order(OrderStatus.delivered, paid: 500).isDue, isTrue);
      expect(order(OrderStatus.delivered, paid: 2000).isDue, isFalse);
    });

    test('are stamped Paid, Partly paid or Unpaid', () {
      expect(order(OrderStatus.delivered).paymentLabel, 'Unpaid');
      expect(order(OrderStatus.delivered, paid: 500).paymentLabel, 'Partly paid');
      expect(order(OrderStatus.delivered, paid: 2000).paymentLabel, 'Paid');
    });

    Future<ProviderContainer> open(WidgetTester tester, String path) async {
      final router = await pumpOptiBook(tester);
      await tester.pumpAndSettle();
      router.push(path);
      await tester.pumpAndSettle();
      return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    }

    Future<Bill> stored(WidgetTester tester, ProviderContainer c, String id) async =>
        (await tester.runAsync(() => c.read(billRepositoryProvider).get(id)))!;

    // Priya's order INV-0003 is ready, ₹1,500 of ₹3,500 still to pay.
    testWidgets('delivering collects the balance and turns the order into the bill', (tester) async {
      final c = await open(tester, '/bills/b3');
      expect(find.text('TO PAY ON PICK-UP'), findsOneWidget);
      await tester.tap(find.text('Deliver'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Collect ₹1,500 and deliver'));
      await tester.pumpAndSettle();

      final b = await stored(tester, c, 'b3');
      expect(b.status, OrderStatus.delivered);
      expect(b.hasDue, isFalse);
      expect(b.payments.last.amount, 1500);
      final today = DateTime.now();
      expect(b.deliveryDate, DateTime(today.year, today.month, today.day), reason: 'dated the day it was handed over');
      expect(find.text('Share bill'), findsWidgets);
      expect(find.text('Download'), findsOneWidget);
    });

    testWidgets('delivered unpaid, then Mark as paid settles it', (tester) async {
      final c = await open(tester, '/bills/b3');
      await tester.tap(find.text('Deliver'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Deliver, ₹1,500 to be paid later'));
      await tester.pumpAndSettle();
      expect((await stored(tester, c, 'b3')).isDue, isTrue);
      expect(find.text('BALANCE DUE'), findsOneWidget);
      expect(find.text('Partly paid'), findsOneWidget);

      await tester.tap(find.text('Mark as paid'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Mark as paid').last);
      await tester.pumpAndSettle();
      final b = await stored(tester, c, 'b3');
      expect(b.hasDue, isFalse);
      expect(b.paymentLabel, 'Paid');
    });

    // Ramesh's INV-0002 is in the lab.
    testWidgets('marking ready asks nothing; a button sends the message when wanted', (tester) async {
      final c = await open(tester, '/bills/b2');
      expect(find.text('Send “ready” message'), findsNothing);
      await tester.tap(find.text('Mark ready'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing, reason: 'no “let them know?” question on every order');
      expect((await stored(tester, c, 'b2')).status, OrderStatus.ready);
      expect(find.text('Send “ready” message'), findsOneWidget);
    });

    // M14: a second tap made before the screen shows the first would be refused by the rules.
    testWidgets('a second status tap while the first is saving is ignored', (tester) async {
      final c = await open(tester, '/bills/b2');
      await tester.ensureVisible(find.text('Ordered'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark ready'));
      await tester.tap(find.text('Ordered'));
      await tester.pumpAndSettle();
      expect((await stored(tester, c, 'b2')).status, OrderStatus.ready);
      expect(find.textContaining('Couldn’t save'), findsNothing);
    });

    // M10: a delivered bill is the customer's bill; one stray tap mustn't undo that.
    testWidgets('moving a delivered bill back asks first', (tester) async {
      final c = await open(tester, '/bills/b3');
      await tester.tap(find.text('Deliver'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Collect ₹1,500 and deliver'));
      await tester.pumpAndSettle();
      expect((await stored(tester, c, 'b3')).status, OrderStatus.delivered);

      ScaffoldMessenger.of(tester.element(find.text('Ordered'))).removeCurrentSnackBar();
      await tester.ensureVisible(find.text('Ordered'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ordered'));
      await tester.pumpAndSettle();
      expect(find.text('Move back'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect((await stored(tester, c, 'b3')).status, OrderStatus.delivered, reason: 'Cancel leaves it delivered');

      await tester.tap(find.text('In lab'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move back'));
      await tester.pumpAndSettle();
      final b = await stored(tester, c, 'b3');
      expect(b.status, OrderStatus.inLab);
      expect(b.payments.last.amount, 1500, reason: 'its payments stay');
    });

    testWidgets('the Bills tab lists delivered orders only', (tester) async {
      final router = await pumpOptiBook(tester);
      await tester.pumpAndSettle();
      router.go('/bills');
      await tester.pumpAndSettle();
      expect(find.textContaining('INV-0001'), findsOneWidget);
      expect(find.textContaining('INV-0004'), findsOneWidget);
      expect(find.textContaining('INV-0002'), findsNothing, reason: 'still in the lab: an order, not yet a bill');
    });
  });

  test('an item’s kind is guessed from its name', () {
    expect(guessCategory('Blue-cut lens'), ItemCategory.lens);
    expect(guessCategory('Bausch contact lenses'), ItemCategory.contactLens);
    expect(guessCategory('Lens solution 120ml'), ItemCategory.accessory);
    expect(guessCategory('Frame repair'), ItemCategory.service);
    expect(guessCategory('Titan T2040'), ItemCategory.frame);
    expect(guessCategory('Reading glasses'), ItemCategory.frame);
  });
}
