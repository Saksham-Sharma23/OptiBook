// The WhatsApp messages customers get: friendly, by first name, no bill numbers.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/models/shop.dart';
import 'package:optibook/data/prefs.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/features/billing/customer_messages.dart';
import 'package:optibook/features/settings/customer_messages_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/test_app.dart';

void main() {
  const shop = ShopSettings(name: 'Drishti Opticals');
  Bill order({double paid = 0}) => Bill(
    id: 'b1',
    billNo: 'INV-0042',
    customerId: 'c1',
    customerName: 'Ramesh Kumar',
    customerMobile: '9876543210',
    date: DateTime(2026, 12, 1),
    status: OrderStatus.ready,
    items: const [BillItem(name: 'Frame', rate: 2000)],
    payments: [if (paid > 0) Payment(id: 'p1', amount: paid, date: DateTime(2026, 12, 1))],
  );

  test('the ready message greets by first name and names the shop', () {
    final m = readyMessage(order(paid: 2000), shop);
    expect(m, startsWith('Hi Ramesh, good news!'));
    expect(m, contains('Drishti Opticals'));
    expect(m, isNot(contains('balance')), reason: 'nothing left to pay');
  });

  test('the ready message mentions what is left to pay', () {
    expect(readyMessage(order(paid: 500), shop), contains('The balance is ₹1,500.'));
  });

  test('the payment reminder is gentle and says how much', () {
    final m = paymentReminder(order(paid: 500), shop);
    expect(m, startsWith('Hi Ramesh,'));
    expect(m, contains('₹1,500 is still pending'));
  });

  test('no message, in any style, shows the bill number', () {
    for (final style in MessageStyle.values) {
      for (final m in [readyMessage(order(), shop, style), paymentReminder(order(), shop, style)]) {
        expect(m, isNot(contains('INV')), reason: style.label);
        expect(m, contains('Ramesh'), reason: style.label);
        expect(m, contains('Drishti Opticals'), reason: style.label);
      }
    }
  });

  test('every style mentions the balance only when one is due', () {
    for (final style in MessageStyle.values) {
      expect(readyMessage(order(paid: 500), shop, style), contains('₹1,500'), reason: style.label);
      expect(readyMessage(order(paid: 2000), shop, style), isNot(contains('₹')), reason: style.label);
    }
  });

  test('the chosen style is kept on the phone; Friendly until one is chosen', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final app = ProviderContainer(overrides: [prefsProvider.overrideWithValue(prefs)]);
    expect(app.read(readyStyleProvider), MessageStyle.friendly);
    await app.read(readyStyleProvider.notifier).set(MessageStyle.hindi);
    await app.read(reminderStyleProvider.notifier).set(MessageStyle.short);
    app.dispose();

    final again = ProviderContainer(overrides: [prefsProvider.overrideWithValue(prefs)]);
    expect(again.read(readyStyleProvider), MessageStyle.hindi);
    expect(again.read(reminderStyleProvider), MessageStyle.short);
  });

  testWidgets('Settings → Customer messages shows each style in full and saves the one tapped', (tester) async {
    final router = await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    router.push('/settings/messages');
    await tester.pumpAndSettle();
    expect(find.text('WHEN AN ORDER IS READY'), findsOneWidget);
    expect(find.textContaining('Hi Ramesh, good news!'), findsOneWidget);

    await tester.tap(find.text('Formal').first);
    await tester.pumpAndSettle();
    final app = ProviderScope.containerOf(tester.element(find.text('Formal').first));
    expect(app.read(readyStyleProvider), MessageStyle.formal);
    expect(app.read(reminderStyleProvider), MessageStyle.friendly, reason: 'each message is chosen on its own');
  });

  group('Write your own', () {
    test('fills in the name, shop and balance', () {
      final m = fillTemplate('Namaste {name} ji! {shop} se: {balance} baaki hai.', order(paid: 500), shop);
      expect(m, 'Namaste Ramesh ji! Drishti Opticals se: ₹1,500 baaki hai.');
    });

    test('a [bracketed] part is left out when nothing is due, and tidied', () {
      const t = 'Hi {name}, ready at {shop}.[ Please bring {balance}.] See you!';
      expect(
        fillTemplate(t, order(paid: 500), shop),
        'Hi Ramesh, ready at Drishti Opticals. Please bring ₹1,500. See you!',
      );
      expect(fillTemplate(t, order(paid: 2000), shop), 'Hi Ramesh, ready at Drishti Opticals. See you!');
    });

    test('placeholders are forgiving about case and spaces; other braces are left alone', () {
      expect(fillTemplate('{ Name } {SHOP} {price}', order(), shop), 'Ramesh Drishti Opticals {price}');
    });

    test('is used once written; an empty one falls back to Friendly', () {
      expect(readyMessage(order(), shop, MessageStyle.custom, 'Ready, {name}!'), 'Ready, Ramesh!');
      expect(readyMessage(order(), shop, MessageStyle.custom, '  '), readyMessage(order(), shop));
      expect(paymentReminder(order(), shop, MessageStyle.custom, 'Pay {balance} please'), 'Pay ₹2,000 please');
    });

    testWidgets('the editor saves the text and chooses it', (tester) async {
      final router = await pumpOptiBook(tester);
      await tester.pumpAndSettle();
      router.push('/settings/messages');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Write').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Write').first);
      await tester.pumpAndSettle();
      expect(find.text('Your “order ready” message'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Hello ');
      await tester.tap(find.text('+ Name'));
      await tester.pumpAndSettle();
      expect(find.text('Hello Ramesh'), findsWidgets, reason: 'the preview fills in the name');
      await tester.tap(find.text('Save and use this'));
      await tester.pumpAndSettle();

      final app = ProviderScope.containerOf(tester.element(find.byType(CustomerMessagesScreen)));
      expect(app.read(readyCustomProvider), 'Hello {name}');
      expect(app.read(readyStyleProvider), MessageStyle.custom);
      await tester.scrollUntilVisible(find.text('Edit'), -200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Hello Ramesh'), findsOneWidget, reason: 'its row shows the message as written');
    });
  });

  test('how customers are addressed', () {
    expect(greetingName('Ramesh Kumar'), 'Ramesh');
    expect(greetingName('  Priya  '), 'Priya');
    expect(greetingName('Mr Sharma'), 'Mr Sharma');
    expect(greetingName('Dr. Anil Mehta'), 'Dr. Anil Mehta');
    expect(greetingName(''), 'there');
  });
}
