import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/auth/auth_controller.dart';
import 'package:optibook/data/auth/auth_service.dart';
import 'package:optibook/data/device_data.dart';
import 'package:optibook/data/export/shop_export.dart';
import 'package:optibook/data/export/xlsx.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/models/customer.dart';
import 'package:optibook/data/models/prescription.dart';
import 'package:optibook/data/models/shop.dart';
import 'package:optibook/data/models/trash.dart';
import 'package:optibook/data/repositories/firestore_repositories.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';
import 'package:optibook/data/search.dart';
import 'package:optibook/data/session.dart';
import 'package:optibook/data/shop_eraser.dart';

import 'auth_controller_test.dart' show FakeAuthService, FakeDeviceData;

/// Writes are fire-and-forget; give them a moment to land in the fake store.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

const session = ShopSession(shopId: 'shopA', uid: 'owner1');

Bill draftBill(Customer c, {DateTime? date}) => Bill(
      id: '',
      billNo: '',
      customerId: c.id,
      customerName: c.name,
      customerMobile: c.mobile,
      date: date ?? DateTime(2026, 11, 20),
      items: const [BillItem(name: 'Frame', rate: 1000)],
      payments: [Payment(amount: 400, date: DateTime(2026, 11, 20))],
    );

Prescription draftRx(Customer c) => Prescription(
      id: '',
      rxNo: '',
      customerId: c.id,
      customerName: c.name,
      customerMobile: c.mobile,
      date: DateTime(2026, 11, 20),
      right: const EyePower(sph: -1.25),
      left: const EyePower(sph: -1.5),
    );

void main() {
  group('Search keywords', () {
    test('cover name-word prefixes, mobile prefixes, last four digits and numbers', () {
      final k = searchKeywords(names: ['Ramesh Kumar'], mobiles: ['98765 43210'], numbers: ['INV-0042']);
      expect(k, containsAll(['r', 'ram', 'ramesh', 'k', 'kum', 'kumar']));
      expect(k, containsAll(['987', '98765', '9876543210', '3210']));
      expect(k, containsAll(['inv-0042', '0042', '42']));
      expect(k, isNot(contains('98')), reason: 'mobile prefixes start at 3 digits');
    });

    test('match every typed word in any order, as prefixes', () {
      final k = Customer(id: 'c', name: 'Ramesh Kumar', mobile: '9876543210', city: 'Jaipur', createdAt: DateTime(2026)).keywords;
      expect(keywordsMatch(k, 'kumar ramesh'), isTrue);
      expect(keywordsMatch(k, 'ram jai'), isTrue);
      expect(keywordsMatch(k, '3210'), isTrue);
      expect(keywordsMatch(k, 'mesh'), isFalse, reason: 'prefixes, not any substring');
      expect(keywordsMatch(k, 'ramesh sharma'), isFalse);
    });

    test('pick the longest word for the server and keep bill numbers whole', () {
      expect(searchToken('ram kumar'), 'kumar');
      expect(searchToken('  INV-0042 '), 'inv-0042');
      expect(searchToken('RX-T-7F3K'), 'rx-t-7f3k');
      expect(searchToken('anne-marie'), 'marie', reason: 'a hyphenated name is two words');
      expect(searchToken(''), isNull);
      expect(searchToken('Venkataramanarayanan'), 'venkataramanara', reason: 'capped at the stored prefix length');
    });

    // M4: phone numbers as people type them.
    test('a typed phone number becomes its digits, without +91 or a leading 0', () {
      expect(queryTerms('+91 98765 43210'), ['9876543210']);
      expect(queryTerms('098765 43210'), ['9876543210']);
      expect(queryTerms('98765-43210'), ['9876543210']);
      expect(queryTerms('(98765) 432'), ['98765432']);
      expect(queryTerms('98765'), ['98765']);
      expect(queryTerms('2024-0042'), ['2024-0042'], reason: 'a bill number with a digit prefix stays whole');
    });

    // M4: two name words are looked up as a pair, so a common surname can't hide anyone.
    test('the first name word is stored paired with each other word, both ways round', () {
      final k = searchKeywords(names: ['Ramesh Kumar']);
      expect(k, containsAll(['ramesh k', 'ramesh kum', 'ramesh kumar', 'kumar r', 'kumar ramesh']));
      expect(searchKeywords(names: ['Priya']).where((w) => w.contains(' ')), isEmpty);
      expect(searchTokens('Ramesh Kumar'), ['ramesh kumar', 'ramesh'], reason: 'then the longest word, as before');
      expect(searchTokens('ram k'), ['ram k', 'ram']);
      expect(searchTokens('ramesh'), ['ramesh']);
      expect(searchTokens('ram 98765'), ['98765'], reason: 'a number is not paired');
    });

    test('work for Hindi names and stay within the rules limit', () {
      final hindi = searchKeywords(names: ['राम कुमार']);
      expect(keywordsMatch(hindi, 'राम'), isTrue);
      final long = searchKeywords(names: [List.filled(20, 'abcdefghijklmnop').join(' x')]);
      expect(long.length, lessThanOrEqualTo(kMaxKeywords));
    });
  });

  group('Firestore search and paging', () {
    late FakeFirebaseFirestore db;
    late FirestoreCustomerRepository customers;
    late FirestoreBillRepository bills;
    late FirestorePrescriptionRepository rxs;

    setUp(() {
      db = FakeFirebaseFirestore();
      customers = FirestoreCustomerRepository(db, session);
      bills = FirestoreBillRepository(db, session);
      rxs = FirestorePrescriptionRepository(db, session);
    });

    Future<Customer> add(String name, String mobile) =>
        customers.save(Customer(id: '', name: name, mobile: mobile, createdAt: DateTime(2026)));

    test('finds customers by any name word or mobile, beyond the first page', () async {
      for (var i = 0; i < 60; i++) {
        await add('Person ${i.toString().padLeft(2, '0')}', '90000000${i.toString().padLeft(2, '0')}');
      }
      await add('Ramesh Kumar', '9876543210');
      await settle();

      expect(await customers.watchPage(limit: 50).first, hasLength(50));
      expect((await customers.search('kum').first).map((c) => c.name), ['Ramesh Kumar']);
      expect((await customers.search('98765').first).map((c) => c.name), ['Ramesh Kumar']);
      expect((await customers.search('kumar ram').first).map((c) => c.name), ['Ramesh Kumar']);
      expect(await customers.search('kumar sharma').first, isEmpty);
      expect(await customers.count(), 61);
    });

    // M4: "Ram Kumar" used to be missed when more than 50 Kumars came first.
    test('two name words find the person however many share the surname', () async {
      for (var i = 0; i < 60; i++) {
        await add('Aa${i.toString().padLeft(2, '0')} Kumar', '91000000${i.toString().padLeft(2, '0')}');
      }
      await add('Ram Kumar', '9876543210');
      await settle();
      expect((await customers.search('ram kumar').first).map((c) => c.name), ['Ram Kumar']);
      expect((await customers.search('kumar ram').first).map((c) => c.name), ['Ram Kumar']);
      expect((await customers.search('ram k').first).map((c) => c.name), ['Ram Kumar']);
      expect((await customers.search('+91 98765 43210').first).map((c) => c.name), ['Ram Kumar']);
    });

    test('a record saved before name pairs is still found by two words', () async {
      final old = searchKeywords(names: ['Sita Devi'], mobiles: ['9812345678']).where((k) => !k.contains(' '));
      await db.doc('shops/shopA/customers/old1').set({
        ...Customer(id: '', name: 'Sita Devi', mobile: '9812345678', createdAt: DateTime(2026)).toMap(),
        'keywords': old.toList(),
      });
      await settle();
      expect((await customers.search('sita devi').first).map((c) => c.name), ['Sita Devi']);
    });

    test('finds bills and prescriptions by number or customer, and follows a rename', () async {
      final c = await add('Asha Rao', '9000000001');
      await bills.save(draftBill(c));
      await rxs.save(draftRx(c));
      await settle();

      expect(await bills.search('inv-0001').first, hasLength(1));
      expect(await bills.search('1').first, hasLength(1));
      expect(await rxs.search('asha').first, hasLength(1));

      await customers.save(c.copyWith(name: 'Asha Iyer'));
      await settle();
      expect(await bills.search('iyer').first, hasLength(1));
      expect(await rxs.search('iyer').first, hasLength(1));
      expect(await bills.search('rao').first, isEmpty);
    });

    test('pages bills by status and prescriptions by date range', () async {
      final c = await add('Asha Rao', '9000000001');
      await bills.save(draftBill(c));
      await bills.save(draftBill(c).copyWith(status: OrderStatus.delivered));
      final rx = await rxs.save(draftRx(c));
      await settle();

      expect(await bills.watchRecent(status: OrderStatus.delivered).first, hasLength(1));
      expect(await rxs.watchRecent(from: DateTime(2026, 11, 20), to: DateTime(2026, 11, 20)).first, [isA<Prescription>()]);
      expect(await rxs.watchRecent(from: DateTime(2026, 11, 21)).first, isEmpty);
      expect(rx.id, isNotEmpty);
    });

    test('older records get keywords once (schema 2)', () async {
      await db.doc('shops/shopA/customers/old').set({
        'name': 'Old Timer', 'nameLower': 'old timer', 'mobile': '9111111111',
        'createdAt': Timestamp.fromDate(DateTime(2025)), 'schema': 1,
      });
      expect(await customers.search('timer').first, isEmpty);
      expect(await customers.upgradeOldRecords(), 1);
      await settle();
      final raw = (await db.doc('shops/shopA/customers/old').get()).data()!;
      expect(raw['schema'], kSchemaVersion);
      expect(raw['updatedBy'], session.uid);
      expect(await customers.search('timer').first, hasLength(1));
      expect(await customers.upgradeOldRecords(), 0);
    });

    test('a temporary number made permanent is searchable by its new number', () async {
      final c = await add('Asha Rao', '9000000001');
      await db.doc('shops/shopA/bills/t1').set({
        ...(toFirestore(draftBill(c).toMap()..['billNo'] = 'INV-T-7F3K') as Map).cast<String, dynamic>(),
        'numberPending': true, 'schema': kSchemaVersion,
      });
      expect(await bills.finalizePendingNumbers(), 1);
      final raw = (await db.doc('shops/shopA/bills/t1').get()).data()!;
      expect(raw['billNo'], 'INV-0001');
      expect(raw['keywords'], containsAll(['inv-0001', 'asha']));
    });
  });

  group('Trash (Firestore)', () {
    late FakeFirebaseFirestore db;
    late FirestoreCustomerRepository customers;
    late FirestoreBillRepository bills;
    late FirestorePrescriptionRepository rxs;
    late FirestoreTrashRepository trash;

    setUp(() {
      db = FakeFirebaseFirestore();
      customers = FirestoreCustomerRepository(db, session);
      bills = FirestoreBillRepository(db, session);
      rxs = FirestorePrescriptionRepository(db, session);
      trash = FirestoreTrashRepository(db, session);
    });

    Future<(Customer, Bill, Prescription)> seed() async {
      final c = await customers.save(Customer(id: '', name: 'Asha Rao', mobile: '9000000001', createdAt: DateTime(2026)));
      final b = await bills.save(draftBill(c));
      final r = await rxs.save(draftRx(c));
      await settle();
      return (c, b, r);
    }

    test('deleting a customer moves them with their bills and prescriptions, as one group', () async {
      final (c, b, r) = await seed();
      await customers.delete(c.id);
      await settle();

      expect(await customers.get(c.id), isNull);
      expect(await bills.get(b.id), isNull);
      expect(await rxs.get(r.id), isNull);
      final entries = await trash.watch().first;
      expect(entries.map((e) => e.collection).toSet(), {'customers', 'bills', 'prescriptions'});
      expect(entries.every((e) => e.groupId == c.id), isTrue);
      final groups = TrashGroup.of(entries);
      expect(groups.single.lead.title, 'Asha Rao');
      expect(groups.single.count('bills'), 1);

      final raw = (await db.doc('shops/shopA/trash/${b.id}').get()).data()!;
      expect(raw['deletedBy'], session.uid);
      expect((raw['data'] as Map)['billNo'], 'INV-0001', reason: 'the stored record, unchanged');

      await trash.restore(c.id);
      await settle();
      expect((await customers.get(c.id))?.name, 'Asha Rao');
      expect((await bills.get(b.id))?.billNo, 'INV-0001');
      expect((await rxs.get(r.id))?.right.sph, -1.25);
      expect(await trash.watch().first, isEmpty);
      final restored = (await db.doc('shops/shopA/bills/${b.id}').get()).data()!;
      expect(restored['createdBy'], session.uid);
      expect(restored['date'], isA<Timestamp>());
    });

    test('restoring a bill brings back its trashed customer too', () async {
      final (c, b, r) = await seed();
      await bills.delete(b.id);
      await settle();
      await customers.delete(c.id);
      await settle();
      expect(TrashGroup.of(await trash.watch().first), hasLength(2));

      await trash.restore(b.id);
      await settle();
      expect(await customers.get(c.id), isNotNull);
      expect(await bills.get(b.id), isNotNull);
      expect(await rxs.get(r.id), isNotNull);
      expect(await trash.watch().first, isEmpty);
    });

    test('purge, empty and the 30-day cleanup remove entries for good', () async {
      final (c, b, r) = await seed();
      await bills.delete(b.id);
      await rxs.delete(r.id);
      await settle();
      await trash.purge(b.id);
      await settle();
      expect((await trash.watch().first).map((e) => e.id), [r.id]);

      expect(await trash.purgeExpired(), 0);
      expect(await trash.purgeExpired(now: DateTime.now().add(const Duration(days: 31))), 1);
      await settle();
      expect(await trash.watch().first, isEmpty);

      await customers.delete(c.id);
      await settle();
      await trash.empty();
      await settle();
      expect(await trash.watch().first, isEmpty);
    });
  });

  group('Trash (demo data)', () {
    test('works the same way in memory', () async {
      final mem = MemoryDatabase()..let(seedDemoData);
      final customers = MemoryCustomerRepository(mem);
      final trash = MemoryTrashRepository(mem);
      final before = mem.bills.values.where((b) => b.customerId == 'c0').length;
      await customers.delete('c0');
      expect(mem.customers['c0'], isNull);
      expect(TrashGroup.of(await trash.watch().first).single.count('bills'), before);
      await trash.restore('c0');
      expect(mem.customers['c0']?.name, 'Ramesh Kumar');
      expect(mem.bills.values.where((b) => b.customerId == 'c0'), hasLength(before));
      expect(await MemoryCustomerRepository(mem).search('ramesh').first, hasLength(1));
    });
  });

  group('Export', () {
    test('column names and Excel dates', () {
      expect([columnName(0), columnName(25), columnName(26), columnName(701), columnName(702)], ['A', 'Z', 'AA', 'ZZ', 'AAA']);
      expect(excelDate(DateTime(2026, 11, 28)), 46354);
      expect(excelDate(DateTime(2026, 11, 28, 12)), 46354.5);
    });

    test('text that could run as a formula is neutralised', () {
      expect(formulaSafe('=HYPERLINK("http://x")'), '\'=HYPERLINK("http://x")');
      expect(formulaSafe('+91 98765'), "'+91 98765");
      expect(formulaSafe('@SUM(A1)'), "'@SUM(A1)");
      expect(formulaSafe('Ramesh'), 'Ramesh');
    });

    ShopExport sample() {
      final c = Customer(id: 'c1', name: '=HYPERLINK("x")', mobile: '9876543210', createdAt: DateTime(2026, 1, 2));
      return ShopExport(
        settings: const ShopSettings(name: 'Drishti Opticals'),
        customers: [c],
        prescriptions: [draftRx(c)],
        bills: [Bill.fromMap('b1', draftBill(c).toMap()..['billNo'] = 'INV-0001')],
        exportedAt: DateTime(2026, 11, 28, 10, 30),
      );
    }

    test('builds a workbook with five sheets, numbers as numbers and escaped text', () {
      final e = sample();
      expect(e.fileStem, 'OptiBook Drishti Opticals 2026-11-28');
      final zip = ZipDecoder().decodeBytes(e.toXlsx());
      String part(String name) => utf8.decode(zip.findFile(name)!.content as List<int>);

      expect(zip.findFile('[Content_Types].xml'), isNotNull);
      final workbook = part('xl/workbook.xml');
      for (final s in ['Customers', 'Prescriptions', 'Bills', 'Items', 'Payments']) {
        expect(workbook, contains('name="$s"'));
      }
      final customers = part('xl/worksheets/sheet1.xml');
      expect(customers, contains("'=HYPERLINK(&quot;x&quot;)"));
      expect(customers, contains('<v>1000.0</v>'), reason: 'billed total as a number');
      final rx = part('xl/worksheets/sheet2.xml');
      expect(rx, contains('<v>-1.25</v>'), reason: 'a minus power stays a number, not escaped text');
      final payments = part('xl/worksheets/sheet5.xml');
      expect(payments, contains('<v>400.0</v>'));
    });

    test('JSON backup has every record with its id, without search keywords', () {
      final json = jsonDecode(utf8.decode(sample().toJson())) as Map<String, dynamic>;
      expect(json['format'], 'optibook-export');
      expect((json['customers'] as List).single['id'], 'c1');
      expect((json['bills'] as List).single['billNo'], 'INV-0001');
      expect((json['customers'] as List).single.containsKey('keywords'), isFalse);
    });
  });

  group('Delete my shop', () {
    late FakeFirebaseFirestore db;

    Future<void> seedShop() async {
      await db.doc('shops/shopA').set({'name': 'Shop A', 'ownerUid': 'owner1'});
      await db.doc('shops/shopA/members/owner1').set({'role': 'owner', 'active': true});
      await db.doc('shops/shopA/members/staff1').set({'role': 'staff', 'active': true});
      await db.doc('shops/shopA/counters/bill').set({'value': 3});
      await db.doc('shops/shopA/counters/rx').set({'value': 2});
      await db.doc('users/owner1').set({'shopId': 'shopA', 'role': 'owner'});
      for (final name in kShopCollections) {
        for (var i = 0; i < 3; i++) {
          await db.doc('shops/shopA/$name/x$i').set({'n': i});
        }
      }
      await db.doc('shops/shopB/customers/keep').set({'name': 'Other shop'});
    }

    Future<int> left() async {
      var n = (await db.doc('shops/shopA').get()).exists ? 1 : 0;
      n += (await db.doc('users/owner1').get()).exists ? 1 : 0;
      for (final name in [...kShopCollections, 'members', 'counters']) {
        n += (await db.collection('shops/shopA/$name').get()).docs.length;
      }
      return n;
    }

    setUp(() async {
      db = FakeFirebaseFirestore();
      await seedShop();
    });

    test('the eraser removes every document of the shop and nothing else', () async {
      final steps = <String>[];
      await ShopEraser(db, session).eraseAll(onProgress: steps.add);
      expect(await left(), 0);
      expect((await db.doc('shops/shopB/customers/keep').get()).exists, isTrue);
      expect(steps, [...kShopCollections, 'members', 'shop']);
    });

    test('the controller confirms identity, erases, then deletes the account', () async {
      final auth = FakeAuthService()..shopOf['owner1'] = 'shopA';
      final c = ProviderContainer(overrides: [
        authServiceProvider.overrideWithValue(auth),
        deviceDataProvider.overrideWithValue(FakeDeviceData()),
        firestoreProvider.overrideWithValue(db),
      ]);
      addTearDown(c.dispose);
      c.listen(authControllerProvider, (_, _) {}, fireImmediately: true);
      auth.emit(const AuthUser(uid: 'owner1', email: 'o@example.com', usesPassword: true));
      await settle();
      expect(c.read(authControllerProvider), isA<SignedIn>());

      final ctrl = c.read(authControllerProvider.notifier);
      await expectLater(ctrl.deleteShopAndAccount(password: 'wrong'), throwsA(isA<AuthFailure>()));
      expect(await left(), greaterThan(0), reason: 'a wrong password deletes nothing');

      await ctrl.deleteShopAndAccount(password: 'secret-123');
      await settle();
      expect(await left(), 0);
      expect(auth.deleted, isTrue);
      expect(c.read(authControllerProvider), isA<SignedOut>());
    });
  });
}

extension _Let<T> on T {
  T let(void Function(T) f) {
    f(this);
    return this;
  }
}
