import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/core/contact_picker.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';
import 'package:optibook/widgets/customer_entry.dart';

import 'support/test_app.dart';

void main() {
  group('numbers from contacts', () {
    test('Indian formats become 10 digits', () {
      expect(normaliseMobile('+91 98765-43210'), '9876543210');
      expect(normaliseMobile('919876543210'), '9876543210');
      expect(normaliseMobile('098765 43210'), '9876543210');
      expect(normaliseMobile('(987) 654 3210'), '9876543210');
      expect(normaliseMobile('+44 20 7946 0958'), '442079460958', reason: 'other countries keep their digits');
    });
  });

  group('CustomerEntryController', () {
    test('needs a name; the phone is optional but must be 10 digits when typed', () {
      final c = CustomerEntryController();
      addTearDown(c.dispose);
      expect(c.problem, contains('name'));
      c.name.text = 'Anita Rao';
      expect(c.problem, isNull, reason: 'no phone is fine');
      c.mobile.text = '98765';
      expect(c.problem, contains('10 digits'));
      c.mobile.text = '9876501234';
      expect(c.problem, isNull);
      c.age.text = '150';
      expect(c.problem, contains('age'));
    });

    test('a typed customer is saved once, then reused', () async {
      final repo = MemoryCustomerRepository(MemoryDatabase());
      final c = CustomerEntryController();
      addTearDown(c.dispose);
      c.name.text = 'Anita Rao';
      c.city.text = 'Jaipur';
      c.age.text = '34';
      final saved = await c.saveIfNew(repo);
      expect(saved.id, isNotEmpty);
      expect((await repo.get(saved.id))?.city, 'Jaipur');
      expect(saved.mobile, isEmpty);
      expect(c.linked?.id, saved.id);
      expect((await c.saveIfNew(repo)).id, saved.id, reason: 'saving again must not make a second customer');
    });

    test('unlinking clears the fields for a new customer', () {
      final c = CustomerEntryController();
      addTearDown(c.dispose);
      c.name.text = 'x';
      c.unlink();
      expect(c.name.text, isEmpty);
      expect(c.linked, isNull);
    });
  });

  group('on the new prescription form', () {
    Future<void> open(WidgetTester tester, String path) async {
      final router = await pumpOptiBook(tester);
      await tester.pumpAndSettle();
      router.push(path);
      await tester.pumpAndSettle();
    }

    testWidgets('the header shows the next RX number and today’s date', (tester) async {
      await open(tester, '/prescriptions/new');
      expect(find.textContaining(RegExp(r'^RX-\d{4}  ·  ')), findsOneWidget);
    });

    testWidgets('a saved customer appears while typing the name; Use links them', (tester) async {
      await open(tester, '/prescriptions/new');
      await tester.enterText(find.widgetWithText(TextField, 'Customer name *'), 'Ram');
      await tester.pump(const Duration(milliseconds: 400)); // search waits for typing to pause
      await tester.pumpAndSettle();
      expect(find.textContaining('Ramesh Kumar'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Use'));
      await tester.pumpAndSettle();
      expect(find.text('Ramesh Kumar'), findsOneWidget, reason: 'shown as the linked customer');
      expect(find.widgetWithText(TextButton, 'Change'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Customer name *'), findsNothing);
    });

    testWidgets('a saved customer also appears while typing their number', (tester) async {
      await open(tester, '/prescriptions/new');
      await tester.enterText(find.widgetWithText(TextField, 'Mobile number'), '98123');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.textContaining('Priya Sharma'), findsOneWidget);
    });

    testWidgets('a customer opened from their profile comes pre-linked', (tester) async {
      final router = await pumpOptiBook(tester);
      await tester.pumpAndSettle();
      router.push('/bills/new?customerId=c1');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextButton, 'Change'), findsWidgets);
    });
  });
}
