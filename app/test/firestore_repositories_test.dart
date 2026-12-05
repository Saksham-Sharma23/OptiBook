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

      expect(b1.billNo, 'TO-0001');
      expect(b2.billNo, 'TO-0002');
      expect(r1.rxNo, 'RX-0001');
      expect((await db.doc('shops/shopA/counters/bill').get())['value'], 2);
      expect((await db.doc('shops/shopA/bills/${b1.id}').get())['numberPending'], isFalse);
    });

    test('editing a bill keeps its number', () async {
      final c = await addCustomer('Keep', '9000000008');
      await settle();
      final b = await bills.save(draftBill(c));
      await settle();
      final edited = await bills.save(b.copyWith(status: OrderStatus.ready), original: b);
      await settle();
      expect(edited.billNo, b.billNo);
      expect((await bills.get(b.id))!.status, OrderStatus.ready);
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

      final due = await bills.watchDue().first;
      final open = await bills.watchOpenOrders().first;
      final today = await bills.watchActivityOn(now).first;

      expect(due.map((b) => b.id).toSet(), {paidToday.id, newToday.id});
      expect(open.map((b) => b.id).toSet(), {paidToday.id, newToday.id});
      expect(today.map((b) => b.id).toSet(), {paidToday.id, newToday.id});
      expect(await bills.watchRecent(limit: 2).first, hasLength(2));

      final stats = computeDashboardStats(todayActivity: today, due: due, open: open, now: now);
      expect(stats.todaySales, 2000); // only the bill created today
      expect(stats.todayBills, 1);
      expect(stats.todayCollection, 500); // payment received today on the older bill
      expect(stats.pendingDues, 1500 + 2000);
      expect(stats.readyOrders, 1);
      expect(stats.inProgressOrders, 1);
    });

    test('a bill leaves the dues list once fully paid', () async {
      final c = await addCustomer('Pay', '9000000010');
      await settle();
      final b = await bills.save(draftBill(c));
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
