import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/core/optics.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/models/customer.dart';
import 'package:optibook/data/models/prescription.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';

Bill _bill({String id = 'x', List<BillItem> items = const [], DiscountType type = DiscountType.flat, double discount = 0, List<double> paid = const []}) {
  return Bill(
    id: id,
    billNo: 'INV-1',
    customerId: 'c',
    customerName: 'A',
    customerMobile: '9999999999',
    date: DateTime(2026, 1, 1),
    items: items,
    discountType: type,
    discountValue: discount,
    payments: [for (final p in paid) Payment(amount: p, date: DateTime(2026, 1, 1))],
  );
}

void main() {
  group('Bill maths', () {
    const items = [BillItem(name: 'Frame', rate: 1500), BillItem(name: 'Lens', qty: 2, rate: 800)];

    test('subtotal, total and balance', () {
      final b = _bill(items: items, paid: [1000]);
      expect(b.subtotal, 3100);
      expect(b.total, 3100);
      expect(b.balance, 2100);
      expect(b.hasDue, isTrue);
    });

    test('flat and percent discount', () {
      expect(_bill(items: items, discount: 100).total, 3000);
      expect(_bill(items: items, type: DiscountType.percent, discount: 10).total, 2790);
    });

    test('discount never exceeds subtotal', () {
      expect(_bill(items: items, discount: 99999).total, 0);
    });

    test('fully paid has no due', () {
      expect(_bill(items: items, paid: [3000, 100]).hasDue, isFalse);
    });

    test('survives a map round trip', () {
      final b = _bill(items: items, type: DiscountType.percent, discount: 5, paid: [500]);
      final back = Bill.fromMap(b.id, b.toMap());
      expect(back.total, b.total);
      expect(back.balance, b.balance);
      expect(back.items.length, 2);
    });
  });

  group('Optics', () {
    test('formats powers with sign', () {
      expect(Optics.power(1.25), '+1.25');
      expect(Optics.power(-0.5), '-0.50');
      expect(Optics.power(0), '0.00');
      expect(Optics.power(null), '');
    });

    test('value lists have 0.25 steps', () {
      expect(Optics.sphValues.first, -20);
      expect(Optics.sphValues.last, 20);
      expect(Optics.sphValues.length, 161);
      expect(Optics.addValues.first, 0.75);
      expect(Optics.addValues.last, 3.5);
    });

    test('transposition: -2.00 / -1.00 x 180 -> -3.00 / +1.00 x 90', () {
      final t = Optics.transpose(const EyePower(sph: -2, cyl: -1, axis: 180));
      expect(t.sph, -3);
      expect(t.cyl, 1);
      expect(t.axis, 90);
    });

    test('transposition axis wraps to 1..180', () {
      expect(Optics.transpose(const EyePower(sph: 1, cyl: -0.5, axis: 90)).axis, 180);
      expect(Optics.transpose(const EyePower(sph: 1, cyl: -0.5, axis: 100)).axis, 10);
    });

    test('transposing twice returns the original', () {
      const p = EyePower(sph: 1.25, cyl: -0.75, axis: 35);
      final back = Optics.transpose(Optics.transpose(p));
      expect(back.sph, p.sph);
      expect(back.cyl, p.cyl);
      expect(back.axis, p.axis);
    });

    test('near power adds ADD to SPH', () {
      final n = Optics.nearPower(const EyePower(sph: -1, cyl: -0.5, axis: 90, add: 2));
      expect(n.sph, 1);
      expect(n.cyl, -0.5);
      expect(n.add, isNull);
    });

    test('spherical equivalent rounds to 0.25', () {
      expect(Optics.sphericalEquivalent(const EyePower(sph: -2, cyl: -1)), -2.5);
      expect(Optics.sphericalEquivalent(const EyePower(sph: -2, cyl: -0.75)), -2.5);
    });
  });

  group('Memory repositories', () {
    test('assigns sequential bill numbers and streams updates', () async {
      final db = MemoryDatabase();
      final customers = MemoryCustomerRepository(db);
      final bills = MemoryBillRepository(db);
      final c = await customers.save(Customer(id: '', name: 'Test', mobile: '9000000000', createdAt: DateTime.now()));
      expect(c.id, isNotEmpty);

      final emitted = <int>[];
      final sub = bills.watchForCustomer(c.id).listen((l) => emitted.add(l.length));
      final b1 = await bills.save(_bill(id: '').copyWith(customerId: c.id));
      final b2 = await bills.save(_bill(id: '').copyWith(customerId: c.id));
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(b1.billNo, 'INV-0001');
      expect(b2.billNo, 'INV-0002');
      expect(emitted.last, 2);
    });

    test('renaming a customer updates their bills', () async {
      final db = MemoryDatabase();
      final customers = MemoryCustomerRepository(db);
      final bills = MemoryBillRepository(db);
      final c = await customers.save(Customer(id: '', name: 'Old', mobile: '9000000000', createdAt: DateTime.now()));
      final b = await bills.save(_bill(id: '').copyWith(customerId: c.id, customerName: 'Old'));
      await customers.save(c.copyWith(name: 'New'));
      expect((await bills.get(b.id))!.customerName, 'New');
    });

    test('demo data seeds consistently', () {
      final db = MemoryDatabase();
      seedDemoData(db);
      expect(db.customers.values, hasLength(5));
      expect(db.bills.values.where((b) => b.hasDue), isNotEmpty);
    });
  });
}
