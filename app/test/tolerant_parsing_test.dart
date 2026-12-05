// M2: a damaged or unexpected record must not stop a list from loading, and records
// from newer versions of the app must still open.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/models/customer.dart';
import 'package:optibook/data/models/parse.dart';
import 'package:optibook/data/models/prescription.dart';
import 'package:optibook/data/models/shop.dart';
import 'package:optibook/data/models/trash.dart';
import 'package:optibook/data/repositories/firestore_repositories.dart';
import 'package:optibook/data/session.dart';

void main() {
  group('helpers', () {
    test('unknown or missing enum names fall back', () {
      expect(enumOr(OrderStatus.values, 'ready', OrderStatus.ordered), OrderStatus.ready);
      expect(enumOr(OrderStatus.values, 'cancelled', OrderStatus.ordered), OrderStatus.ordered);
      expect(enumOr(OrderStatus.values, 3, OrderStatus.ordered), OrderStatus.ordered);
    });

    test('numbers come in any shape', () {
      expect(intOr(42.0), 42); // web delivers whole numbers as doubles
      expect(intOr('7'), 7);
      expect(numOr('1,5'), 0);
      expect(numOrNull(double.nan), isNull);
      expect(intOrNull(null), isNull);
    });

    test('dates come as text, DateTime or milliseconds', () {
      expect(dateOrNull('2026-11-28T10:00:00.000'), DateTime(2026, 11, 28, 10));
      expect(dateOrNull('yesterday'), isNull);
      expect(dateOrNull(DateTime(2026)), DateTime(2026));
      expect(dateOrNull(0), DateTime.fromMillisecondsSinceEpoch(0));
    });

    test('lists drop items of the wrong type', () {
      expect(strings(['a', 1, null, 'b']), ['a', 'b']);
      expect(
        maps([
          {'a': 1},
          'x',
          null,
        ]),
        [
          {'a': 1},
        ],
      );
      expect(strings('not a list'), isEmpty);
    });
  });

  group('models', () {
    test('a bill with odd values still opens', () {
      final b = Bill.fromMap('b1', {
        'billNo': 7, // wrong type
        'customerId': 'c1',
        'date': '2026-11-28T00:00:00.000',
        'items': [
          {'name': 'Frame', 'category': 'goggles', 'qty': 1.0, 'rate': '1500'},
          'junk',
        ],
        'status': 'cancelled', // added by a newer app
        'discountType': null,
        'payments': [
          {'amount': 500, 'mode': 'cheque'},
        ],
        'terms': ['No returns', 3],
        'version': 2.0,
      });
      expect(b.billNo, '');
      expect(b.items.single.category, ItemCategory.frame);
      expect(b.items.single.rate, 1500);
      expect(b.status, OrderStatus.ordered);
      expect(b.payments.single.mode, PaymentMode.cash);
      expect(b.balance, 1000);
      expect(b.terms, ['No returns']);
      expect(b.version, 2);
    });

    test('a bill with no customer or date is a BadRecord', () {
      expect(() => Bill.fromMap('b', {'date': '2026-11-28T00:00:00.000'}), throwsA(isA<BadRecord>()));
      expect(() => Bill.fromMap('b', {'customerId': 'c1'}), throwsA(isA<BadRecord>()));
    });

    test('an unknown status is not written back by an unrelated edit', () {
      final b = Bill.fromMap('b', {'customerId': 'c1', 'date': '2026-11-28T00:00:00.000', 'status': 'cancelled'});
      expect(BillPatch(b, b.copyWith(notes: 'call first')).fields.keys, ['notes']);
    });

    test('customers, prescriptions and settings tolerate odd values', () {
      final c = Customer.fromMap('c', {'name': 'Asha', 'age': 41.0});
      expect(c.age, 41);
      expect(c.mobile, '');
      final r = Prescription.fromMap('r', {
        'customerId': 'c',
        'date': '2026-11-28T00:00:00.000',
        'type': 'implant',
        'right': {'sph': '-1.25', 'axis': 90.0},
        'left': 'junk',
        'photoPaths': ['a.jpg', 5],
      });
      expect(r.type, RxType.spectacle);
      expect(r.right.sph, -1.25);
      expect(r.right.axis, 90);
      expect(r.left.sph, isNull);
      expect(r.photoPaths, ['a.jpg']);
      expect(ShopSettings.fromMap({'name': 5, 'terms': 'x'}).name, 'My Optical Shop');
    });

    test('a damaged record can still go to the Trash', () {
      expect(trashLabel('bills', 'b9', {}).title, 'Damaged record');
      expect(keywordsOf('bills', 'b9', {}), isEmpty);
    });
  });

  test('one damaged bill does not stop the list from loading', () async {
    final db = FakeFirebaseFirestore();
    final bills = FirestoreBillRepository(db, const ShopSession(shopId: 's', uid: 'u'));
    final day = Timestamp.fromDate(DateTime(2026, 11, 28));
    await db.doc('shops/s/bills/good').set({'billNo': 'INV-0001', 'customerId': 'c1', 'date': day});
    await db.doc('shops/s/bills/bad').set({'billNo': 'INV-0002', 'date': day}); // no customer
    final list = await bills.watchRecent().first;
    expect(list.map((b) => b.billNo), ['INV-0001']);
  });
}
