// The dev-only "Fill with test data" button: it must cover every state the screens
// show, never use a real-looking mobile number, and be removable again.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/models/prescription.dart';
import 'package:optibook/data/repositories/firestore_repositories.dart';
import 'package:optibook/data/session.dart';
import 'package:optibook/data/test_data.dart';

void main() {
  test('fills every state, then removes it all', () async {
    final db = FakeFirebaseFirestore();
    const s = ShopSession(shopId: 's', uid: 'owner');
    final customers = FirestoreCustomerRepository(db, s);
    final rxs = FirestorePrescriptionRepository(db, s);
    final bills = FirestoreBillRepository(db, s);

    final added = await fillTestData(customers: customers, prescriptions: rxs, bills: bills);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(added.customers, 30);
    expect(added.prescriptions, greaterThanOrEqualTo(40));
    expect(added.bills, greaterThanOrEqualTo(35));

    final cs = await customers.all();
    expect(cs, hasLength(30));
    // Never a real Indian mobile number (those start with 6–9); some have none.
    expect(cs.every((c) => c.mobile.isEmpty || (c.mobile.startsWith('5') && c.mobile.length == 10)), isTrue);
    expect(cs.any((c) => c.mobile.isEmpty), isTrue);

    final bs = await bills.all();
    expect(bs.map((b) => b.status).toSet(), OrderStatus.values.toSet());
    expect(bs.any((b) => b.hasDue), isTrue);
    expect(bs.any((b) => !b.hasDue && b.payments.isNotEmpty), isTrue);
    expect(bs.any((b) => b.payments.isEmpty), isTrue);
    expect(bs.any((b) => b.payments.length >= 3), isTrue);
    expect(bs.any((b) => b.items.length >= 10), isTrue);
    expect(bs.any((b) => b.discountType == DiscountType.percent), isTrue);
    expect(bs.map((b) => b.billNo).toSet(), hasLength(bs.length)); // every number different

    final rs = await rxs.all();
    expect(rs.map((r) => r.type).toSet(), RxType.values.toSet());
    expect(rs.map((r) => r.source).toSet(), RxSource.values.toSet());

    expect(await removeTestData(customers), 30);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await customers.all(), isEmpty);
    expect(await bills.all(), isEmpty);
    expect(await rxs.all(), isEmpty);
  });
}
