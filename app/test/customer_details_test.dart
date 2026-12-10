import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/data/models/customer.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';
import 'package:optibook/widgets/customer_entry.dart';
import 'package:optibook/widgets/person_fields.dart';

import 'support/test_app.dart';

// Date of birth, sex and address: the details shops take on an order slip.
void main() {
  group('date of birth', () {
    test('is typed as DD/MM/YYYY and must be a real, past date', () {
      expect(parseDob('14/03/1992'), DateTime(1992, 3, 14));
      expect(parseDob('4/3/1992'), DateTime(1992, 3, 4));
      expect(parseDob('31/02/1992'), isNull, reason: 'no 31st of February');
      expect(parseDob('14/03/92'), isNull, reason: 'needs the full year');
      expect(parseDob('14/03/1850'), isNull);
      expect(parseDob(dobText(DateTime.now().add(const Duration(days: 2)))), isNull, reason: 'not in the future');
      expect(dobProblem(''), isNull, reason: 'it is optional');
      expect(dobProblem('14/03'), contains('DD/MM/YYYY'));
      expect(dobProblem('31/02/1992'), contains('Check'));
    });

    test('gives the age, counting a birthday only once it has come', () {
      final dob = DateTime(1990, 6, 15);
      expect(ageOn(dob, DateTime(2026, 6, 14)), 35);
      expect(ageOn(dob, DateTime(2026, 6, 15)), 36);
      expect(ageOn(dob, DateTime(2026, 12, 6)), 36);
    });

    test('is stored as a plain date, and read back', () {
      final c = Customer(
        id: 'c',
        name: 'Anita Rao',
        mobile: '',
        dob: DateTime(1992, 3, 14),
        gender: 'F',
        address: '12 MG Road',
        createdAt: DateTime(2026),
      );
      final m = c.toMap();
      expect(m['dob'], '1992-03-14');
      expect(m['age'], ageOn(DateTime(1992, 3, 14), DateTime.now()), reason: 'age kept in step for the export');
      final back = Customer.fromMap('c', m);
      expect(back.dob, DateTime(1992, 3, 14));
      expect(back.genderLabel, 'Female');
      expect(back.address, '12 MG Road');
      expect(Customer.fromMap('c', {...m, 'dob': ''}).dob, isNull);
      expect(Customer.fromMap('c', {...m, 'dob': 7}).dob, isNull, reason: 'a bad value is ignored, not fatal');
    });

    test('without one, the typed age is used', () {
      final c = Customer(id: 'c', name: 'Anita', mobile: '', age: 40, createdAt: DateTime(2026));
      expect(c.ageNow, 40);
      expect(c.toMap().containsKey('dob'), isFalse, reason: 'left out, for rules that predate it');
    });
  });

  group('a new customer typed on a bill or prescription', () {
    test('keeps their date of birth, sex and address', () async {
      final repo = MemoryCustomerRepository(MemoryDatabase());
      final c = CustomerEntryController();
      addTearDown(c.dispose);
      c.name.text = 'Anita Rao';
      c.dob.text = '14/03/1992';
      c.gender = 'F';
      c.address.text = '12 MG Road, Civil Lines';
      c.city.text = 'Jaipur';
      expect(c.problem, isNull);
      final saved = await repo.get((await c.saveIfNew(repo)).id);
      expect(saved?.dob, DateTime(1992, 3, 14));
      expect(saved?.ageNow, ageOn(DateTime(1992, 3, 14), DateTime.now()));
      expect(saved?.gender, 'F');
      expect(saved?.address, '12 MG Road, Civil Lines');
    });

    test('a half-typed date of birth stops the save', () {
      final c = CustomerEntryController();
      addTearDown(c.dispose);
      c.name.text = 'Anita Rao';
      c.dob.text = '14/03';
      expect(c.problem, contains('date of birth'));
      c.dob.clear();
      expect(c.problem, isNull);
    });

    test('starting over clears the sex too', () {
      final c = CustomerEntryController();
      addTearDown(c.dispose);
      c.gender = 'M';
      c.unlink();
      expect(c.gender, isEmpty);
    });
  });

  testWidgets('typing the date of birth fills in the age', (tester) async {
    final router = await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    router.push('/bills/new');
    await tester.pumpAndSettle();

    // The optional details are folded away until opened.
    await tester.tap(find.text('Age, sex and address'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'DOB'), '14031992');
    await tester.pump();
    expect(find.text('14/03/1992'), findsOneWidget, reason: 'slashes added while typing');
    final age = tester.widget<TextFormField>(find.widgetWithText(TextFormField, 'Age'));
    expect(age.controller!.text, '${ageOn(DateTime(1992, 3, 14), DateTime.now())}');
    expect(find.text('Sex'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Address'), findsOneWidget);
  });
}
