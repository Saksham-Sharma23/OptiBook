// Birthday wishes: the week's birthdays on Home, a WhatsApp wish for each, and a tick
// so nobody is wished twice.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/data/birthdays.dart';
import 'package:optibook/data/models/customer.dart';
import 'package:optibook/data/models/shop.dart';
import 'package:optibook/data/prefs.dart';
import 'package:optibook/data/repositories/firestore_repositories.dart';
import 'package:optibook/data/session.dart';
import 'package:optibook/features/billing/customer_messages.dart';
import 'package:optibook/features/birthdays/birthdays_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/test_app.dart';

const session = ShopSession(shopId: 'shopA', uid: 'owner1');
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

Customer person(String name, {DateTime? dob, String mobile = '9876543210'}) =>
    Customer(id: name.toLowerCase(), name: name, mobile: mobile, dob: dob, createdAt: DateTime(2026));

void main() {
  group('Birthday days', () {
    test('a customer with a date of birth stores its day and month; one without stores nothing', () {
      expect(person('Ramesh', dob: DateTime(1974, 3, 4)).toMap()['birthday'], '03-04');
      expect(person('Priya').toMap().containsKey('birthday'), isFalse);
    });

    test('the next 7 days run across the end of the month and year', () {
      final keys = birthdayKeysFrom(DateTime(2026, 12, 28, 15));
      expect(keys.keys, ['12-28', '12-29', '12-30', '12-31', '01-01', '01-02', '01-03']);
      expect(keys['01-02'], DateTime(2027, 1, 2));
    });

    test('29 February is wished on 28 February in other years, and on the day in leap years', () {
      expect(birthdayKeysFrom(DateTime(2027, 2, 25))['02-29'], DateTime(2027, 2, 28));
      expect(birthdayKeysFrom(DateTime(2028, 2, 25))['02-29'], DateTime(2028, 2, 29));
    });

    test('upcoming birthdays: soonest first, then by name, with the age they turn', () {
      final today = DateTime(2026, 12, 10);
      final list = upcomingBirthdays([
        person('Zoya', dob: DateTime(1990, 12, 12)),
        person('Amit', dob: DateTime(2000, 12, 12)),
        person('Sunita', dob: DateTime(1965, 12, 10)),
        person('Later', dob: DateTime(1990, 12, 20)),
        person('NoDob'),
      ], today);
      expect(list.map((b) => b.customer.name), ['Sunita', 'Amit', 'Zoya']);
      expect(list.first.today, isTrue);
      expect(list.first.turning, 61);
      expect(list[1].daysAway, 2);
      expect(birthdayWhen(list.first), 'Today');
    });
  });

  group('Stored and looked up (Firestore)', () {
    late FakeFirebaseFirestore db;
    late FirestoreCustomerRepository customers;

    setUp(() {
      db = FakeFirebaseFirestore();
      customers = FirestoreCustomerRepository(db, session);
    });

    test('only the customers born in those days are read', () async {
      await customers.save(person('Ramesh', dob: DateTime(1974, 3, 4)));
      await customers.save(person('Priya', dob: DateTime(1998, 7, 1)));
      await customers.save(person('Amit'));
      await settle();
      final found = await customers.watchBirthdays(['03-03', '03-04', '03-05']).first;
      expect(found.map((c) => c.name), ['Ramesh']);
      expect(await customers.watchBirthdays(const []).first, isEmpty);
    });

    test('removing the date of birth removes the birthday', () async {
      final saved = await customers.save(person('Ramesh', dob: DateTime(1974, 3, 4)));
      await settle();
      await customers.save(saved.copyWith(clearDob: true));
      await settle();
      final raw = (await db.doc('shops/shopA/customers/${saved.id}').get()).data()!;
      expect(raw['birthday'], '');
      expect(await customers.watchBirthdays(['03-04']).first, isEmpty);
    });

    test('older customers get their birthday (and name pairs) when upgraded', () async {
      final old = person('Sita Devi', dob: DateTime(1980, 5, 6)).toMap()
        ..remove('birthday')
        ..['keywords'] = ['sita', 'devi']
        ..['schema'] = 3;
      await db.doc('shops/shopA/customers/old1').set(old);
      expect(await customers.upgradeOldRecords(), 1);
      await settle();
      final raw = (await db.doc('shops/shopA/customers/old1').get()).data()!;
      expect(raw['birthday'], '05-06');
      expect(raw['keywords'], contains('sita devi'));
      expect(raw['schema'], kSchemaVersion);
    });
  });

  group('Wished', () {
    test('a tick lasts for that birthday, is kept after a restart, and old ones are dropped', () async {
      SharedPreferences.setMockInitialValues({'birthdaysWished': '{"gone": 2020}'});
      final prefs = await SharedPreferences.getInstance();
      final app = ProviderContainer(overrides: [prefsProvider.overrideWithValue(prefs)]);
      final b = UpcomingBirthday(customer: person('Ramesh'), date: DateTime(2026, 12, 12), daysAway: 2);
      final wishes = app.read(birthdayWishesProvider.notifier);
      expect(wishes.wished(b), isFalse);
      await wishes.mark(b);
      expect(app.read(birthdayWishesProvider.notifier).wished(b), isTrue);
      expect(app.read(birthdayWishesProvider).containsKey('gone'), isFalse);

      final again = ProviderContainer(overrides: [prefsProvider.overrideWithValue(prefs)]);
      expect(again.read(birthdayWishesProvider.notifier).wished(b), isTrue);
      final nextYear = UpcomingBirthday(customer: b.customer, date: DateTime(2027, 12, 12), daysAway: 2);
      expect(again.read(birthdayWishesProvider.notifier).wished(nextYear), isFalse, reason: 'wished again next year');
    });
  });

  group('The wish', () {
    const shop = ShopSettings(name: 'Drishti Opticals');
    final ramesh = person('Ramesh Kumar');

    test('every style greets by first name and names the shop', () {
      for (final style in MessageStyle.values) {
        final m = birthdayWish(ramesh, shop, style);
        expect(m, contains('Ramesh'), reason: style.label);
        expect(m, isNot(contains('Kumar')), reason: style.label);
        expect(m, contains('Drishti Opticals'), reason: style.label);
      }
    });

    test('the owner’s own words, with the name and shop filled in', () {
      expect(
        birthdayWish(ramesh, shop, MessageStyle.custom, 'Happy birthday {name}! 10% off this week at {shop}.'),
        'Happy birthday Ramesh! 10% off this week at Drishti Opticals.',
      );
      expect(birthdayWish(ramesh, shop, MessageStyle.custom, ' '), birthdayWish(ramesh, shop));
    });
  });

  group('On screen (demo data: Priya’s birthday is two days away)', () {
    testWidgets('Home shows the week’s birthdays, and the list offers a wish', (tester) async {
      await pumpOptiBook(tester);
      await tester.pumpAndSettle();
      expect(find.text('1 birthday this week'), findsOneWidget);
      await tester.ensureVisible(find.text('1 birthday this week'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1 birthday this week'));
      await tester.pumpAndSettle();

      expect(find.text('Priya Sharma'), findsOneWidget);
      expect(find.text('Turns 28'), findsOneWidget);
      expect(find.text('Wish'), findsOneWidget);
    });

    testWidgets('Settings → Customer messages has the birthday wish', (tester) async {
      final router = await pumpOptiBook(tester);
      await tester.pumpAndSettle();
      router.push('/settings/messages');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('BIRTHDAY WISH'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('BIRTHDAY WISH'), findsOneWidget);
    });
  });
}
