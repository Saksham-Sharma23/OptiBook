import 'dart:async';
import 'dart:math';

import '../models/bill.dart';
import '../models/customer.dart';
import '../models/prescription.dart';
import '../models/shop.dart';
import 'repositories.dart';

String newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${Random().nextInt(1 << 20).toRadixString(36)}';

/// A tiny observable collection shared by the in-memory repositories.
class _Collection<T> {
  _Collection(this._idOf);
  final String Function(T) _idOf;
  final Map<String, T> _items = {};
  final _changes = StreamController<void>.broadcast();

  List<T> get values => _items.values.toList();
  T? operator [](String id) => _items[id];

  void put(T item) {
    _items[_idOf(item)] = item;
    _changes.add(null);
  }

  void remove(String id) {
    _items.remove(id);
    _changes.add(null);
  }

  /// Emits the current query result on listen, then after every change.
  Stream<List<T>> watch(List<T> Function(List<T>) query) =>
      _watchChanges(_changes.stream, () => query(values));
}

Stream<R> _watchChanges<R>(Stream<Object?> changes, R Function() read) {
  late final StreamController<R> out;
  StreamSubscription<Object?>? sub;
  out = StreamController<R>(
    onListen: () {
      out.add(read());
      sub = changes.listen((_) => out.add(read()));
    },
    onCancel: () => sub?.cancel(),
  );
  return out.stream;
}

class MemoryDatabase {
  final customers = _Collection<Customer>((c) => c.id);
  final prescriptions = _Collection<Prescription>((p) => p.id);
  final bills = _Collection<Bill>((b) => b.id);
  ShopSettings settings = const ShopSettings();
  final settingsChanges = StreamController<ShopSettings>.broadcast();
  int rxCounter = 0;
  int billCounter = 0;
}

T? _first<T>(List<T> l) => l.isEmpty ? null : l.first;

class MemoryCustomerRepository implements CustomerRepository {
  MemoryCustomerRepository(this.db);
  final MemoryDatabase db;

  @override
  Stream<List<Customer>> watchAll() =>
      db.customers.watch((l) => l..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())));

  @override
  Stream<Customer?> watch(String id) => db.customers.watch((l) => l.where((c) => c.id == id).toList()).map(_first);

  @override
  Future<Customer?> get(String id) async => db.customers[id];

  @override
  Future<Customer?> findByMobile(String mobile) async {
    for (final c in db.customers.values) {
      if (c.mobile == mobile) return c;
    }
    return null;
  }

  @override
  Future<Customer> save(Customer customer) async {
    final saved = customer.id.isEmpty
        ? Customer.fromMap(newId(), customer.toMap()..['createdAt'] = DateTime.now().toIso8601String())
        : customer;
    db.customers.put(saved);
    // Keep denormalised names on prescriptions and bills in step.
    for (final rx in db.prescriptions.values.where((r) => r.customerId == saved.id)) {
      db.prescriptions.put(rx.copyWith(customerName: saved.name, customerMobile: saved.mobile));
    }
    for (final b in db.bills.values.where((b) => b.customerId == saved.id)) {
      db.bills.put(b.copyWith(customerName: saved.name, customerMobile: saved.mobile));
    }
    return saved;
  }

  @override
  Future<void> delete(String id) async {
    for (final rx in db.prescriptions.values.where((r) => r.customerId == id)) {
      db.prescriptions.remove(rx.id);
    }
    for (final b in db.bills.values.where((b) => b.customerId == id)) {
      db.bills.remove(b.id);
    }
    db.customers.remove(id);
  }
}

class MemoryPrescriptionRepository implements PrescriptionRepository {
  MemoryPrescriptionRepository(this.db);
  final MemoryDatabase db;

  List<Prescription> _newestFirst(Iterable<Prescription> l) => l.toList()..sort((a, b) => b.date.compareTo(a.date));

  @override
  Stream<List<Prescription>> watchRecent({int limit = kRecentLimit}) =>
      db.prescriptions.watch((l) => _newestFirst(l).take(limit).toList());

  @override
  Stream<List<Prescription>> watchForCustomer(String customerId) =>
      db.prescriptions.watch((l) => _newestFirst(l.where((r) => r.customerId == customerId)));

  @override
  Stream<Prescription?> watch(String id) =>
      db.prescriptions.watch((l) => l.where((r) => r.id == id).toList()).map(_first);

  @override
  Future<Prescription?> get(String id) async => db.prescriptions[id];

  @override
  Future<Prescription> save(Prescription rx) async {
    var saved = rx;
    if (rx.id.isEmpty) {
      db.rxCounter++;
      final no = '${db.settings.rxPrefix}-${db.rxCounter.toString().padLeft(4, '0')}';
      saved = Prescription.fromMap(newId(), rx.toMap()..['rxNo'] = no);
    }
    db.prescriptions.put(saved);
    return saved;
  }

  @override
  Future<void> delete(String id) async => db.prescriptions.remove(id);

  @override
  Future<int?> count() async => db.prescriptions.values.length;

  @override
  Future<int> finalizePendingNumbers() async => 0; // demo data is never offline
}

class MemoryBillRepository implements BillRepository {
  MemoryBillRepository(this.db);
  final MemoryDatabase db;

  List<Bill> _newestFirst(Iterable<Bill> l) => l.toList()..sort((a, b) => b.date.compareTo(a.date));

  @override
  Stream<List<Bill>> watchRecent({int limit = kRecentLimit}) =>
      db.bills.watch((l) => _newestFirst(l).take(limit).toList());

  @override
  Stream<List<Bill>> watchDue() => db.bills.watch((l) => _newestFirst(l.where((b) => b.hasDue)));

  @override
  Stream<List<Bill>> watchOpenOrders() => db.bills.watch((l) => _newestFirst(l.where((b) => b.isOpenOrder)));

  @override
  Stream<List<Bill>> watchActivityOn(DateTime day) =>
      db.bills.watch((l) => _newestFirst(l.where((b) => b.activeOn(day))));

  @override
  Stream<List<Bill>> watchForCustomer(String customerId) =>
      db.bills.watch((l) => _newestFirst(l.where((b) => b.customerId == customerId)));

  @override
  Stream<Bill?> watch(String id) => db.bills.watch((l) => l.where((b) => b.id == id).toList()).map(_first);

  @override
  Future<Bill?> get(String id) async => db.bills[id];

  @override
  Future<Bill> save(Bill bill) async {
    var saved = bill;
    if (bill.id.isEmpty) {
      db.billCounter++;
      final no = '${db.settings.billPrefix}-${db.billCounter.toString().padLeft(4, '0')}';
      saved = Bill.fromMap(newId(), bill.toMap()..['billNo'] = no);
    }
    db.bills.put(saved);
    return saved;
  }

  @override
  Future<void> delete(String id) async => db.bills.remove(id);

  @override
  Future<int?> count() async => db.bills.values.length;

  @override
  Future<int> finalizePendingNumbers() async => 0;
}

class MemorySettingsRepository implements SettingsRepository {
  MemorySettingsRepository(this.db);
  final MemoryDatabase db;

  @override
  Stream<ShopSettings> watch() => _watchChanges(db.settingsChanges.stream, () => db.settings);

  @override
  Future<ShopSettings> get() async => db.settings;

  @override
  Future<void> save(ShopSettings settings) async {
    db.settings = settings;
    db.settingsChanges.add(settings);
  }
}

/// Fills the in-memory database with realistic demo records.
void seedDemoData(MemoryDatabase db) {
  final now = DateTime.now();
  DateTime daysAgo(int d, [int hour = 11]) => DateTime(now.year, now.month, now.day - d, hour);

  db.settings = const ShopSettings(
    name: 'Drishti Opticals',
    ownerName: 'Shop Owner',
    phone: '9876500000',
    address: 'Main Market, Sector 12',
    billPrefix: 'INV',
    rxPrefix: 'RX',
  );

  final people = [
    ('Ramesh Kumar', '9876543210', 52, 'M', 'Delhi'),
    ('Priya Sharma', '9812345678', 28, 'F', 'Gurugram'),
    ('Amit Verma', '9898989898', 35, 'M', 'Noida'),
    ('Sunita Devi', '9765432109', 61, 'F', 'Delhi'),
    ('Rahul Mehta', '9123456780', 19, 'M', 'Faridabad'),
  ];
  final customers = <Customer>[];
  for (var i = 0; i < people.length; i++) {
    final p = people[i];
    final c = Customer(
      id: 'c$i',
      name: p.$1,
      mobile: p.$2,
      age: p.$3,
      gender: p.$4,
      city: p.$5,
      createdAt: daysAgo(40 - i * 5),
    );
    customers.add(c);
    db.customers.put(c);
  }

  Prescription rx(int n, Customer c, int ago, EyePower r, EyePower l,
      {double? ipd = 62, String checkedBy = 'Self', RxSource source = RxSource.inShop}) {
    db.rxCounter = n;
    return Prescription(
      id: 'rx$n',
      rxNo: 'RX-${n.toString().padLeft(4, '0')}',
      customerId: c.id,
      customerName: c.name,
      customerMobile: c.mobile,
      date: daysAgo(ago),
      source: source,
      right: r,
      left: l,
      ipdDistance: ipd,
      ipdNear: ipd == null ? null : ipd - 3,
      checkedBy: checkedBy,
      doctorName: source == RxSource.doctor ? 'Dr. A. Gupta' : '',
    );
  }

  final rxs = [
    rx(1, customers[0], 400, const EyePower(sph: 1.00, cyl: -0.50, axis: 90, add: 2.00),
        const EyePower(sph: 1.25, cyl: -0.75, axis: 85, add: 2.00)),
    rx(2, customers[0], 3, const EyePower(sph: 1.25, cyl: -0.50, axis: 90, add: 2.25),
        const EyePower(sph: 1.50, cyl: -0.75, axis: 80, add: 2.25)),
    rx(3, customers[1], 10, const EyePower(sph: -2.00, cyl: -0.75, axis: 180, va: '6/6'),
        const EyePower(sph: -2.25, cyl: -0.50, axis: 170, va: '6/6'),
        source: RxSource.doctor),
    rx(4, customers[2], 1, const EyePower(sph: -0.75), const EyePower(sph: -1.00, cyl: -0.25, axis: 10)),
    rx(5, customers[3], 0, const EyePower(sph: 2.50, add: 2.75), const EyePower(sph: 2.75, add: 2.75)),
  ];
  for (final r in rxs) {
    db.prescriptions.put(r);
  }

  Bill bill(int n, Customer c, int ago, List<BillItem> items, List<Payment> pays, OrderStatus st,
      {String? rxId, double discount = 0}) {
    db.billCounter = n;
    return Bill(
      id: 'b$n',
      billNo: 'INV-${n.toString().padLeft(4, '0')}',
      customerId: c.id,
      customerName: c.name,
      customerMobile: c.mobile,
      prescriptionId: rxId,
      date: daysAgo(ago),
      items: items,
      discountValue: discount,
      payments: pays,
      status: st,
      deliveryDate: daysAgo(ago - 4),
      terms: db.settings.terms,
    );
  }

  final bills = [
    bill(1, customers[0], 400, const [
      BillItem(name: 'Metal frame', rate: 1200),
      BillItem(name: 'Progressive lens', category: ItemCategory.lens, qty: 2, rate: 1500),
    ], [
      Payment(amount: 4200, date: daysAgo(400)),
    ], OrderStatus.delivered, rxId: 'rx1'),
    bill(2, customers[0], 3, const [
      BillItem(name: 'Titan rimless frame', rate: 2500),
      BillItem(name: 'Progressive blue-cut lens', category: ItemCategory.lens, qty: 2, rate: 2200),
    ], [
      Payment(amount: 3000, mode: PaymentMode.upi, date: daysAgo(3)),
    ], OrderStatus.inLab, rxId: 'rx2', discount: 400),
    bill(3, customers[1], 10, const [
      BillItem(name: 'Acetate frame', rate: 1800),
      BillItem(name: 'Anti-glare lens', category: ItemCategory.lens, qty: 2, rate: 800),
      BillItem(name: 'Eye test', category: ItemCategory.service, rate: 100),
    ], [
      Payment(amount: 2000, date: daysAgo(10)),
    ], OrderStatus.ready, rxId: 'rx3'),
    bill(4, customers[2], 0, const [
      BillItem(name: 'Monthly contact lenses', category: ItemCategory.contactLens, qty: 2, rate: 900),
      BillItem(name: 'Lens solution 120ml', category: ItemCategory.accessory, rate: 350),
    ], [
      Payment(amount: 2150, mode: PaymentMode.upi, date: daysAgo(0)),
    ], OrderStatus.delivered),
    bill(5, customers[3], 0, const [
      BillItem(name: 'Reading glasses', rate: 600),
      BillItem(name: 'Bifocal lens', category: ItemCategory.lens, qty: 2, rate: 700),
    ], [
      Payment(amount: 1000, date: daysAgo(0)),
    ], OrderStatus.ordered, rxId: 'rx5'),
  ];
  for (final b in bills) {
    db.bills.put(b);
  }
}
