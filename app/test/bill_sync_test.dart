// C4: two phones changing the same bill must not undo each other's work.
// Both "phones" share one fake Firestore; each works from the copy it loaded.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/models/customer.dart';
import 'package:optibook/data/repositories/firestore_repositories.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';
import 'package:optibook/data/session.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

Bill draft(Customer c, {List<Payment> payments = const []}) => Bill(
  id: '',
  billNo: '',
  customerId: c.id,
  customerName: c.name,
  customerMobile: c.mobile,
  date: DateTime(2026, 11, 20),
  items: const [
    BillItem(name: 'Frame', rate: 2000),
    BillItem(name: 'Lens', qty: 2, rate: 1000),
  ],
  payments: payments,
);

Payment pay(double amount, [DateTime? date]) => Payment(amount: amount, date: date ?? DateTime(2026, 11, 28));

void main() {
  late FakeFirebaseFirestore db;
  late FirestoreBillRepository phoneA;
  late FirestoreBillRepository phoneB;
  late Customer c;

  setUp(() async {
    db = FakeFirebaseFirestore();
    phoneA = FirestoreBillRepository(db, const ShopSession(shopId: 's', uid: 'owner'));
    phoneB = FirestoreBillRepository(db, const ShopSession(shopId: 's', uid: 'staff'));
    c = await FirestoreCustomerRepository(
      db,
      const ShopSession(shopId: 's', uid: 'owner'),
    ).save(Customer(id: '', name: 'Ramesh Kumar', mobile: '9876543210', createdAt: DateTime(2026)));
    await settle();
  });

  Future<Map<String, dynamic>> raw(String id) async => (await db.doc('shops/s/bills/$id').get()).data()!;

  test('payments taken on two phones at once are both kept', () async {
    final b = await phoneA.save(draft(c));
    await settle();
    // Both phones have the bill open, with no payments yet.
    final seenByA = (await phoneA.get(b.id))!;
    final seenByB = (await phoneB.get(b.id))!;

    await phoneA.save(seenByA.copyWith(payments: [pay(1000)]), original: seenByA);
    await phoneB.save(seenByB.copyWith(payments: [pay(1500)]), original: seenByB);
    await settle();

    final now = (await phoneA.get(b.id))!;
    expect(now.payments.map((p) => p.amount), unorderedEquals([1000, 1500]));
    expect(now.balance, 1500);
    expect((await raw(b.id))['payments'], isA<Map>());
  });

  test('an edit sends only what changed, so a payment added meanwhile survives', () async {
    final b = await phoneA.save(draft(c));
    await settle();
    final stale = (await phoneA.get(b.id))!;

    // Phone B takes a payment; phone A (still showing the old copy) marks the order ready.
    final current = (await phoneB.get(b.id))!;
    await phoneB.save(current.copyWith(payments: [pay(4000)]), original: current);
    await settle();
    await phoneA.save(stale.copyWith(status: OrderStatus.ready), original: stale);
    await settle();

    final now = (await phoneA.get(b.id))!;
    expect(now.status, OrderStatus.ready);
    expect(now.payments.single.amount, 4000);
    expect(now.hasDue, isFalse);
  });

  test('edits raise the version; payments and unchanged saves do not', () async {
    final b = await phoneA.save(draft(c));
    await settle();
    var current = (await phoneA.get(b.id))!;
    expect(current.version, 0);

    await phoneA.save(current.copyWith(payments: [pay(500)]), original: current);
    await settle();
    current = (await phoneA.get(b.id))!;
    expect(current.version, 0);

    await phoneA.save(current.copyWith(notes: 'Thin lens'), original: current);
    await settle();
    current = (await phoneA.get(b.id))!;
    expect(current.version, 1);
    expect((await raw(b.id))['version'], 1);

    final before = (await raw(b.id))['updatedAt'];
    await phoneA.save(current, original: current); // nothing changed: nothing written
    await settle();
    expect((await raw(b.id))['updatedAt'], before);
  });

  test('removing a payment deletes just that one', () async {
    final b = await phoneA.save(draft(c, payments: [pay(1000), pay(500, DateTime(2026, 11, 27))]));
    await settle();
    final current = (await phoneA.get(b.id))!;
    final keep = current.payments.firstWhere((p) => p.amount == 1000);
    await phoneA.save(current.copyWith(payments: [keep]), original: current);
    await settle();

    final now = (await phoneA.get(b.id))!;
    expect(now.payments.map((p) => p.id), [keep.id]);
    expect((await raw(b.id))['paymentDays'], ['2026-11-28']);
    expect(now.balance, 3000);
  });

  test('a bill saved with a payment list (before ids) is converted when changed', () async {
    await db.doc('shops/s/bills/old').set({
      'billNo': 'INV-0001',
      'customerId': c.id,
      'customerName': c.name,
      'date': Timestamp.fromDate(DateTime(2026, 10, 1)),
      'items': [
        {'name': 'Frame', 'category': 'frame', 'qty': 1, 'rate': 3000},
      ],
      'payments': [
        {'amount': 1000, 'mode': 'cash', 'date': Timestamp.fromDate(DateTime(2026, 10, 1))},
      ],
      'schema': 2,
    });
    final old = (await phoneA.get('old'))!;
    expect(old.payments.single.id, 'p0');

    await phoneA.save(old.copyWith(payments: [...old.payments, pay(500)]), original: old);
    await settle();

    final stored = await raw('old');
    expect(stored['payments'], isA<Map>());
    expect((stored['payments'] as Map).length, 2);
    expect((await phoneA.get('old'))!.balance, 1500);
  });

  test('upgrading old records turns payment lists into maps', () async {
    await db.doc('shops/s/bills/old').set({
      'billNo': 'INV-0001',
      'customerId': c.id,
      'date': Timestamp.fromDate(DateTime(2026, 10, 1)),
      'payments': [
        {'amount': 1000, 'mode': 'upi', 'date': Timestamp.fromDate(DateTime(2026, 10, 1))},
      ],
      'schema': 2,
    });
    expect(await phoneA.upgradeOldRecords(), 1);
    await settle();
    final stored = await raw('old');
    expect(stored['schema'], kSchemaVersion);
    expect((stored['payments'] as Map)['p0']['mode'], 'upi');
  });

  test('updating a bill without the copy it came from is refused', () async {
    final b = await phoneA.save(draft(c));
    expect(() => phoneA.save(b.copyWith(notes: 'x')), throwsArgumentError);
  });

  group('in demo mode (same rules as the cloud)', () {
    late MemoryBillRepository bills;
    setUp(() => bills = MemoryBillRepository(MemoryDatabase()));

    test('an edit from an out-of-date copy is refused', () async {
      final b = await bills.save(draft(c));
      await bills.save(b.copyWith(notes: 'from phone A'), original: b);
      expect(() => bills.save(b.copyWith(status: OrderStatus.ready), original: b), throwsA(isA<BillConflict>()));
    });

    test('payments from two copies are both kept', () async {
      final b = await bills.save(draft(c));
      await bills.save(b.copyWith(payments: [pay(100)]), original: b);
      final saved = await bills.save(b.copyWith(payments: [pay(200)]), original: b);
      expect(saved.payments.map((p) => p.amount), unorderedEquals([100, 200]));
    });
  });

  group('BillPatch', () {
    test('lists only the changed fields', () {
      final b = Bill.fromMap('b', draft(c).toMap());
      final p = BillPatch(b, b.copyWith(status: OrderStatus.inLab, notes: 'x'));
      expect(p.fields.keys, unorderedEquals(['status', 'notes']));
      expect(p.version, 1);
      expect(BillPatch(b, b).isEmpty, isTrue);
    });

    test('a payment alone is not an edit', () {
      final b = Bill.fromMap('b', draft(c).toMap());
      final p = BillPatch(b, b.copyWith(payments: [pay(10)]));
      expect(p.fields, isEmpty);
      expect(p.added, hasLength(1));
      expect(p.version, isNull);
    });

    test('stale totals are spotted', () {
      final b = Bill.fromMap('b', draft(c, payments: [pay(100)]).toMap());
      expect(billTotalsStale(b, b.toMap()), isFalse);
      expect(billTotalsStale(b, b.toMap()..['balance'] = 4000), isTrue);
      expect(billTotalsStale(b, b.toMap()..['paymentDays'] = <String>[]), isTrue);
    });
  });
}
