import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/models/customer.dart';
import 'package:optibook/data/models/prescription.dart';
import 'package:optibook/data/models/shop.dart';
import 'package:optibook/data/providers.dart' show computeDashboardStats;
import 'package:optibook/data/repositories/firestore_repositories.dart';
import 'package:optibook/data/session.dart';

/// Writes are fire-and-forget; give them a moment to land in the fake store.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

const session = ShopSession(shopId: 'shopA', uid: 'owner1');

void main() {
  late FakeFirebaseFirestore db;
  late FirestoreCustomerRepository customers;
  late FirestorePrescriptionRepository rxs;
  late FirestoreBillRepository bills;
  late FirestoreSettingsRepository settings;

  setUp(() {
    db = FakeFirebaseFirestore();
    customers = FirestoreCustomerRepository(db, session);
    rxs = FirestorePrescriptionRepository(db, session);
    bills = FirestoreBillRepository(db, session);
    settings = FirestoreSettingsRepository(db, session);
  });

  Future<Customer> addCustomer(String name, String mobile) =>
      customers.save(Customer(id: '', name: name, mobile: mobile, createdAt: DateTime(2026)));

  Bill draftBill(Customer c, {DateTime? date, List<Payment> payments = const [], OrderStatus status = OrderStatus.ordered}) => Bill(
        id: '',
        billNo: '',
        customerId: c.id,
        customerName: c.name,
        customerMobile: c.mobile,
        date: date ?? DateTime.now(),
        items: const [BillItem(name: 'Frame', rate: 1000), BillItem(name: 'Lens', qty: 2, rate: 500)],
        payments: payments,
        status: status,
      );

  Prescription draftRx(Customer c) => Prescription(
        id: '',
        rxNo: '',
        customerId: c.id,
        customerName: c.name,
        customerMobile: c.mobile,
        date: DateTime.now(),
        right: const EyePower(sph: -1.25),
      );

  group('Customers', () {
    test('are stored under the shop with audit fields and Timestamps', () async {
      final c = await addCustomer('Asha Rao', '9000000001');
      await settle();
      expect(c.id, isNotEmpty);

      final raw = await db.doc('shops/shopA/customers/${c.id}').get();
      expect(raw.exists, isTrue);
      expect(raw['nameLower'], 'asha rao');
      expect(raw['createdBy'], 'owner1');
      expect(raw['updatedBy'], 'owner1');
      expect(raw['schema'], kSchemaVersion);
      expect(raw['createdAt'], isA<Timestamp>());
    });

    test('read back as models, sorted by name, and found by mobile', () async {
      await addCustomer('Zoya', '9000000002');
      await addCustomer('Arjun', '9000000003');
      await settle();

      final list = await customers.watchPage().first;
      expect(list.map((c) => c.name), ['Arjun', 'Zoya']);
      expect((await customers.findByMobile('9000000002'))?.name, 'Zoya');
      expect(await customers.findByMobile('9999999999'), isNull);
    });

    test('renaming updates the copied name on their bills and prescriptions', () async {
      final c = await addCustomer('Old Name', '9000000004');
      await settle();
      final b = await bills.save(draftBill(c));
      final r = await rxs.save(Prescription(
        id: '', rxNo: '', customerId: c.id, customerName: c.name, customerMobile: c.mobile, date: DateTime.now(),
        right: const EyePower(sph: -1),
      ));
      await settle();

      await customers.save(c.copyWith(name: 'New Name'));
      await settle();
      expect((await bills.get(b.id))!.customerName, 'New Name');
      expect((await rxs.get(r.id))!.customerName, 'New Name');
    });

    test('a date of birth is saved, and can be removed again', () async {
      final c = await addCustomer('Anita Rao', '9000000007');
      await settle();
      final doc = db.doc('shops/shopA/customers/${c.id}');
      expect((await doc.get()).data()!.containsKey('dob'), isFalse, reason: 'not written when not given');

      await customers.save(c.copyWith(dob: DateTime(1992, 3, 14)));
      await settle();
      expect((await doc.get()).data()!['dob'], '1992-03-14');
      expect((await customers.get(c.id))!.dob, DateTime(1992, 3, 14));

      await customers.save((await customers.get(c.id))!.copyWith(clearDob: true));
      await settle();
      expect((await doc.get()).data()!['dob'], '', reason: 'the save merges, so it must be cleared outright');
      expect((await customers.get(c.id))!.dob, isNull);
    });

    test('deleting removes their prescriptions and bills too', () async {
      final c = await addCustomer('Gone', '9000000005');
      final keep = await addCustomer('Stays', '9000000006');
      await settle();
      await bills.save(draftBill(c));
      final kept = await bills.save(draftBill(keep));
      await settle();

      await customers.delete(c.id);
      await settle();
      expect(await customers.get(c.id), isNull);
      expect(await bills.watchForCustomer(c.id).first, isEmpty);
      expect((await bills.get(kept.id))?.customerName, 'Stays');
    });
  });

  group('Numbering', () {
    test('bills and prescriptions get sequential numbers with the shop prefix', () async {
      await settings.save(const ShopSettings(name: 'Test Optics', billPrefix: 'TO', rxPrefix: 'RX'));
      await settle();
      final c = await addCustomer('Num', '9000000007');
      await settle();

      final b1 = await bills.save(draftBill(c));
      final b2 = await bills.save(draftBill(c));
      final r1 = await rxs.save(Prescription(
          id: '', rxNo: '', customerId: c.id, customerName: c.name, customerMobile: c.mobile, date: DateTime.now()));
      await settle();

      // Numbered in the order they were saved, once the server has them.
      expect((await bills.get(b1.id))!.billNo, 'TO-0001');
      expect((await bills.get(b2.id))!.billNo, 'TO-0002');
      expect((await rxs.get(r1.id))!.rxNo, 'RX-0001');
      expect((await db.doc('shops/shopA/counters/bill').get())['value'], 2);
      expect((await db.doc('shops/shopA/bills/${b1.id}').get())['numberPending'], isFalse);
    });

    test('saving never waits for a number: a new record comes back with a temporary one', () async {
      final c = await addCustomer('Quick', '9000000010');
      await settle();
      final b = await bills.save(draftBill(c));
      final r = await rxs.save(draftRx(c));
      expect(b.hasTemporaryNumber, isTrue);
      expect(b.billNo, startsWith('INV-T-'));
      expect(r.hasTemporaryNumber, isTrue);

      await settle();
      final stored = (await db.doc('shops/shopA/bills/${b.id}').get()).data()!;
      expect(stored['billNo'], 'INV-0001');
      expect(stored['numberPending'], isFalse);
      expect(stored['keywords'], contains('inv-0001'), reason: 'findable by its permanent number');
      expect(await bills.finalizePendingNumbers(), 0, reason: 'nothing left for background sync');
    });

    test('editing a bill keeps its number', () async {
      final c = await addCustomer('Keep', '9000000008');
      await settle();
      final b = await bills.save(draftBill(c));
      await settle();
      final edited = await bills.save(b.copyWith(status: OrderStatus.ready), original: b);
      await settle();
      expect(edited.billNo, 'INV-0001', reason: 'the permanent number, though the copy edited had the temporary one');
      expect((await bills.get(b.id))!.billNo, 'INV-0001');
      expect((await bills.get(b.id))!.status, OrderStatus.ready);
    });

    test('editing a prescription from a copy with the temporary number keeps the permanent one', () async {
      final c = await addCustomer('Stale', '9000000011');
      await settle();
      final r = await rxs.save(draftRx(c));
      await settle();
      expect(r.hasTemporaryNumber, isTrue, reason: 'the copy the form still holds');

      final edited = await rxs.save(r.copyWith(remarks: 'Blue-cut'));
      await settle();
      expect(edited.rxNo, 'RX-0001');
      final stored = (await db.doc('shops/shopA/prescriptions/${r.id}').get()).data()!;
      expect(stored['rxNo'], 'RX-0001');
      expect(stored['remarks'], 'Blue-cut');
      expect(stored['keywords'], contains('rx-0001'));
    });
  });

  group('Targeted bill queries', () {
    test('due, open orders and today activity return only matching bills', () async {
      final c = await addCustomer('Query', '9000000009');
      await settle();
      final now = DateTime.now();
      final lastWeek = now.subtract(const Duration(days: 7));

      // Paid in full, delivered, last week: matches nothing.
      await bills.save(draftBill(c, date: lastWeek, status: OrderStatus.delivered, payments: [Payment(amount: 2000, date: lastWeek)]));
      // Last week, still due, ready; customer pays part today: due + open + today.
      final paidToday = await bills.save(
          draftBill(c, date: lastWeek, status: OrderStatus.ready, payments: [Payment(amount: 500, date: now)]));
      // Created today, unpaid, ordered: due + open + today.
      final newToday = await bills.save(draftBill(c, date: now));
      await settle();

      final open = await bills.watchOpenOrders().first;
      final today = await bills.watchActivityOn(now).first;

      // Both balances are on orders not yet delivered: paid at pick-up, not owed.
      expect(await bills.watchDue().first, isEmpty);
      expect(open.map((b) => b.id).toSet(), {paidToday.id, newToday.id});
      expect(today.map((b) => b.id).toSet(), {paidToday.id, newToday.id});
      expect(await bills.watchRecent(limit: 2).first, hasLength(2));

      final totals = await bills.totals();
      final stats = computeDashboardStats(todayActivity: today, totals: totals, now: now);
      expect(stats.todaySales, 2000); // only the bill created today
      expect(stats.todayBills, 1);
      expect(stats.todayCollection, 500); // payment received today on the older bill
      expect(stats.pendingDues, 0);
      expect(stats.dueBills, 0);
      expect(stats.readyOrders, 1);
      expect(stats.inProgressOrders, 1);

      // Handed over with ₹1,500 still to pay: now it's owed.
      final stored = (await bills.get(paidToday.id))!;
      await bills.save(stored.copyWith(status: OrderStatus.delivered), original: stored);
      await settle();
      expect((await bills.watchDue().first).map((b) => b.id), [paidToday.id]);
      final after = await bills.totals();
      expect(after.dueBills, 1);
      expect(after.pendingDues, 1500);
      expect(after.readyOrders, 0);
      expect(after.inProgressOrders, 1);
    });

    test('a bill leaves the dues list once fully paid', () async {
      final c = await addCustomer('Pay', '9000000010');
      await settle();
      final b = await bills.save(draftBill(c, status: OrderStatus.delivered));
      await settle();
      expect(await bills.watchDue().first, hasLength(1));

      await bills.save(b.copyWith(payments: [Payment(amount: 2000, date: DateTime.now())]), original: b);
      await settle();
      expect(await bills.watchDue().first, isEmpty);
    });

    test('single-bill stream reflects updates', () async {
      final c = await addCustomer('Watch', '9000000011');
      await settle();
      final b = await bills.save(draftBill(c));
      await settle();
      final seen = <OrderStatus?>[];
      final sub = bills.watch(b.id).listen((x) => seen.add(x?.status));
      await settle();
      await bills.save(b.copyWith(status: OrderStatus.inLab), original: b);
      await settle();
      await sub.cancel();
      expect(seen.first, OrderStatus.ordered);
      expect(seen.last, OrderStatus.inLab);
    });
  });

  group('Settings', () {
    test('default when the shop has none, then saved and read back', () async {
      expect((await settings.get()).billPrefix, 'INV');
      await settings.save(const ShopSettings(name: 'Drishti', phone: '98765', billPrefix: 'DO'));
      await settle();
      final s = await settings.get();
      expect(s.name, 'Drishti');
      expect(s.billPrefix, 'DO');
      expect((await settings.watch().first).phone, '98765');
    });

    test('the price list is saved on its own, and shop details never overwrite it', () async {
      await settings.save(const ShopSettings(name: 'Drishti'));
      await settle();
      await settings.savePriceList(const [
        PriceItem(name: 'Blue-cut lens', category: ItemCategory.lens, price: 1200),
        PriceItem(name: 'Eye test', category: ItemCategory.service, price: 100),
      ]);
      await settle();
      final raw = (await db.doc('shops/shopA').get()).data()!;
      expect(raw['priceList'], hasLength(2));
      expect(raw['updatedBy'], session.uid);

      // Shop details saved later, from a copy without the price list.
      await settings.save(const ShopSettings(name: 'Drishti Opticals'));
      await settle();
      final s = await settings.get();
      expect(s.name, 'Drishti Opticals');
      expect(s.priceList.map((i) => (i.name, i.category, i.price)), [
        ('Blue-cut lens', ItemCategory.lens, 1200.0),
        ('Eye test', ItemCategory.service, 100.0),
      ]);
    });

    test('a price list entry that can’t be read is skipped', () {
      final s = ShopSettings.fromMap({
        'name': 'X',
        'priceList': [
          {'name': 'Frame', 'price': '900'},
          {'price': 50}, // no name
          'not an entry',
        ],
      });
      expect(s.priceList.single.name, 'Frame');
      expect(s.priceList.single.price, 900);
      expect(s.priceList.single.category, ItemCategory.frame);
    });
  });

  group('Isolation', () {
    test('another shop sees none of this shop’s records', () async {
      await addCustomer('Private', '9000000012');
      await settle();
      final other = FirestoreCustomerRepository(db, const ShopSession(shopId: 'shopB', uid: 'x'));
      expect(await other.watchPage().first, isEmpty);
    });
  });

  test('Timestamp conversion round-trips nested payment dates', () {
    final when = DateTime(2026, 11, 27, 10, 30);
    final stored = toFirestore({
      'date': when.toIso8601String(),
      'payments': [
        {'amount': 100, 'date': when.toIso8601String()},
      ],
      'name': 'not a date',
    }) as Map;
    expect(stored['date'], isA<Timestamp>());
    expect((stored['payments'] as List).first['date'], isA<Timestamp>());
    expect(stored['name'], 'not a date');

    final back = fromFirestore(stored) as Map;
    expect(DateTime.parse(back['date'] as String), when);
  });
}
