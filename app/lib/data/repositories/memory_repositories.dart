import 'dart:async';
import 'dart:math';

import '../models/bill.dart';
import '../models/customer.dart';
import '../models/prescription.dart';
import '../models/shop.dart';
import '../models/trash.dart';
import '../search.dart';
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

  /// Emits after every change.
  Stream<void> get changes => _changes.stream;

  /// Emits the current query result on listen, then after every change.
  Stream<List<T>> watch(List<T> Function(List<T>) query) => _watchChanges(_changes.stream, () => query(values));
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
  final trash = _Collection<TrashEntry>((e) => e.id);
  ShopSettings settings = const ShopSettings();
  final settingsChanges = StreamController<ShopSettings>.broadcast();
  int rxCounter = 0;
  int billCounter = 0;
}

T? _first<T>(List<T> l) => l.isEmpty ? null : l.first;

/// Search over a whole in-memory list, the same way Firestore does it: the pair of
/// name words if any record holds it, else the longest word; then every typed word
/// must match.
List<T> _search<T>(List<T> items, String query, List<String> Function(T) keywordsOf) {
  final tokens = searchTokens(query);
  if (tokens.isEmpty) return items.toList();
  List<T> by(String token) => items.where((x) {
    final k = keywordsOf(x);
    return k.contains(token) && keywordsMatch(k, query);
  }).toList();
  if (tokens.length == 2) {
    final paired = items.where((x) => keywordsOf(x).contains(tokens.first)).toList();
    if (paired.isNotEmpty) return by(tokens.first);
  }
  return by(tokens.last);
}

void _trash(MemoryDatabase db, String collection, String id, Map<String, dynamic> data, String groupId) {
  final label = trashLabel(collection, id, data);
  db.trash.put(
    TrashEntry(
      id: id,
      collection: collection,
      groupId: groupId,
      title: label.title,
      subtitle: label.subtitle,
      deletedAt: DateTime.now(),
      data: data,
    ),
  );
}

class MemoryCustomerRepository implements CustomerRepository {
  MemoryCustomerRepository(this.db);
  final MemoryDatabase db;

  static List<Customer> _byName(Iterable<Customer> l) =>
      l.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  @override
  Stream<List<Customer>> watchPage({int limit = kPageSize}) =>
      db.customers.watch((l) => _byName(l).take(limit).toList());

  @override
  Stream<List<Customer>> search(String query, {int limit = kSearchLimit}) =>
      db.customers.watch((l) => _search(_byName(l), query, (c) => c.keywords).take(limit).toList());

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
  Stream<List<Customer>> watchBirthdays(List<String> days) =>
      db.customers.watch((l) => l.where((c) => c.dob != null && days.contains(birthdayKey(c.dob!))).toList());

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
    final c = db.customers[id];
    if (c == null) return;
    for (final rx in db.prescriptions.values.where((r) => r.customerId == id)) {
      _trash(db, 'prescriptions', rx.id, rx.toMap(), id);
      db.prescriptions.remove(rx.id);
    }
    for (final b in db.bills.values.where((b) => b.customerId == id)) {
      _trash(db, 'bills', b.id, b.toMap(), id);
      db.bills.remove(b.id);
    }
    _trash(db, 'customers', id, c.toMap(), id);
    db.customers.remove(id);
  }

  @override
  Future<int?> count() async => db.customers.values.length;

  @override
  Future<List<Customer>> all() async => _byName(db.customers.values);

  @override
  Future<int> upgradeOldRecords() async => 0; // demo records are always current
}

class MemoryPrescriptionRepository implements PrescriptionRepository {
  MemoryPrescriptionRepository(this.db);
  final MemoryDatabase db;

  List<Prescription> _newestFirst(Iterable<Prescription> l) => l.toList()..sort((a, b) => b.date.compareTo(a.date));

  @override
  Stream<List<Prescription>> watchRecent({int limit = kPageSize, DateTime? from, DateTime? to}) {
    bool inRange(Prescription r) {
      final d = DateTime(r.date.year, r.date.month, r.date.day);
      return (from == null || !d.isBefore(DateTime(from.year, from.month, from.day))) &&
          (to == null || !d.isAfter(DateTime(to.year, to.month, to.day)));
    }

    return db.prescriptions.watch((l) => _newestFirst(l.where(inRange)).take(limit).toList());
  }

  @override
  Stream<List<Prescription>> search(String query, {int limit = kSearchLimit}) =>
      db.prescriptions.watch((l) => _search(_newestFirst(l), query, (r) => r.keywords).take(limit).toList());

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
  Future<bool> replacePhoto(String id, String from, String to) async {
    final rx = db.prescriptions[id];
    final i = rx?.photoPaths.indexOf(from) ?? -1;
    if (rx == null || i < 0) return false;
    db.prescriptions.put(rx.copyWith(photoPaths: [...rx.photoPaths]..[i] = to));
    return true;
  }

  @override
  Future<void> delete(String id) async {
    final rx = db.prescriptions[id];
    if (rx == null) return;
    _trash(db, 'prescriptions', id, rx.toMap(), id);
    db.prescriptions.remove(id);
  }

  @override
  Future<int?> count() async => db.prescriptions.values.length;

  @override
  Future<List<Prescription>> all() async => _newestFirst(db.prescriptions.values);

  @override
  Future<int> upgradeOldRecords() async => 0;

  @override
  Future<int> finalizePendingNumbers() async => 0; // demo data is never offline

  @override
  Future<String?> previewNextNumber() async =>
      '${db.settings.rxPrefix}-${(db.rxCounter + 1).toString().padLeft(4, '0')}';
}

class MemoryBillRepository implements BillRepository {
  MemoryBillRepository(this.db);
  final MemoryDatabase db;

  List<Bill> _newestFirst(Iterable<Bill> l) => l.toList()..sort((a, b) => b.date.compareTo(a.date));

  @override
  Stream<List<Bill>> watchRecent({int limit = kPageSize, OrderStatus? status}) =>
      db.bills.watch((l) => _newestFirst(l.where((b) => status == null || b.status == status)).take(limit).toList());

  @override
  Stream<List<Bill>> search(String query, {int limit = kSearchLimit}) =>
      db.bills.watch((l) => _search(_newestFirst(l), query, (b) => b.keywords).take(limit).toList());

  @override
  Stream<List<Bill>> watchDue({int limit = kPageSize}) =>
      db.bills.watch((l) => _newestFirst(l.where((b) => b.isDue)).take(limit).toList());

  @override
  Stream<List<Bill>> watchDueFor(List<String> customerIds) {
    final ids = customerIds.toSet();
    return db.bills.watch((l) => _newestFirst(l.where((b) => b.hasDue && ids.contains(b.customerId))));
  }

  @override
  Stream<List<Bill>> watchOpenOrders() =>
      db.bills.watch((l) => _newestFirst(l.where((b) => b.isOpenOrder)).take(kMaxOpenOrders).toList());

  @override
  Future<BillTotals> totals() async {
    final all = db.bills.values;
    final owed = all.where((b) => b.isDue).toList();
    return BillTotals(
      dueBills: owed.length,
      pendingDues: owed.fold(0.0, (s, b) => s + b.balance),
      readyOrders: all.where((b) => b.status == OrderStatus.ready).length,
      inProgressOrders: all.where((b) => b.status == OrderStatus.ordered || b.status == OrderStatus.inLab).length,
    );
  }

  @override
  Stream<void> get changes => db.bills.changes;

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
  Future<Bill> save(Bill bill, {Bill? original}) async {
    if (bill.id.isEmpty) {
      db.billCounter++;
      final no = '${db.settings.billPrefix}-${db.billCounter.toString().padLeft(4, '0')}';
      final saved = Bill.fromMap(newId(), bill.toMap()..['billNo'] = no);
      db.bills.put(saved);
      return saved;
    }
    // Same rules as the cloud: only what changed is applied, and an edit made from an
    // out-of-date copy is refused (see firestore.rules, billVersionOk).
    if (original == null) throw ArgumentError('Updating a bill needs the copy it was changed from');
    final current = db.bills[bill.id];
    if (current == null) throw StateError('Bill ${bill.billNo} no longer exists');
    final patch = BillPatch(original, bill);
    if (patch.isEmpty) return current;
    if (patch.version != null && current.version != original.version) {
      throw const BillConflict();
    }
    final saved = patch.applyTo(current);
    db.bills.put(saved);
    return saved;
  }

  @override
  Future<void> delete(String id) async {
    final b = db.bills[id];
    if (b == null) return;
    _trash(db, 'bills', id, b.toMap(), id);
    db.bills.remove(id);
  }

  @override
  Future<int?> count() async => db.bills.values.length;

  @override
  Future<List<Bill>> all() async => _newestFirst(db.bills.values);

  @override
  Future<int> upgradeOldRecords() async => 0;

  @override
  Future<int> finalizePendingNumbers() async => 0;

  @override
  Future<String?> previewNextNumber() async =>
      '${db.settings.billPrefix}-${(db.billCounter + 1).toString().padLeft(4, '0')}';
}

class MemoryTrashRepository implements TrashRepository {
  MemoryTrashRepository(this.db);
  final MemoryDatabase db;

  List<TrashEntry> _group(String groupId) => db.trash.values.where((e) => e.groupId == groupId).toList();

  @override
  Stream<List<TrashEntry>> watch() => db.trash.watch((l) => l..sort((a, b) => b.deletedAt.compareTo(a.deletedAt)));

  @override
  Future<void> restore(String groupId) async {
    final entries = {for (final e in _group(groupId)) e.id: e};
    // A bill or prescription needs its customer: bring them back too if they are in the Trash.
    for (final e in entries.values.toList()) {
      final customer = e.collection == 'customers' ? null : db.trash[e.customerId ?? ''];
      if (customer == null || entries.containsKey(customer.id)) continue;
      entries[customer.id] = customer;
      for (final x in _group(customer.groupId)) {
        entries[x.id] = x;
      }
    }
    // Customers first, so restored bills never point at a missing customer.
    final ordered = entries.values.toList()
      ..sort((a, b) => (a.collection == 'customers' ? 0 : 1).compareTo(b.collection == 'customers' ? 0 : 1));
    for (final e in ordered) {
      switch (e.collection) {
        case 'customers':
          db.customers.put(Customer.fromMap(e.id, e.data));
        case 'prescriptions':
          db.prescriptions.put(Prescription.fromMap(e.id, e.data));
        case 'bills':
          db.bills.put(Bill.fromMap(e.id, e.data));
      }
      db.trash.remove(e.id);
    }
  }

  @override
  Future<void> purge(String groupId) async {
    for (final e in _group(groupId)) {
      db.trash.remove(e.id);
    }
  }

  @override
  Future<void> empty() async {
    for (final e in db.trash.values) {
      db.trash.remove(e.id);
    }
  }

  @override
  Future<int> purgeExpired({DateTime? now}) async {
    final cutoff = (now ?? DateTime.now()).subtract(kTrashKeep);
    final old = db.trash.values.where((e) => e.deletedAt.isBefore(cutoff)).toList();
    for (final e in old) {
      db.trash.remove(e.id);
    }
    return old.length;
  }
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
    // As in the cloud: the price list is saved on its own.
    db.settings = settings.copyWith(priceList: db.settings.priceList);
    db.settingsChanges.add(db.settings);
  }

  @override
  Future<void> savePriceList(List<PriceItem> items) async {
    db.settings = db.settings.copyWith(priceList: items.take(kMaxPriceItems).toList());
    db.settingsChanges.add(db.settings);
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
    priceList: [
      PriceItem(name: 'Metal frame', price: 1200),
      PriceItem(name: 'Titan frame', price: 2400),
      PriceItem(name: 'Single vision lens', category: ItemCategory.lens, price: 600),
      PriceItem(name: 'Blue-cut lens', category: ItemCategory.lens, price: 1200),
      PriceItem(name: 'Progressive lens', category: ItemCategory.lens, price: 4500),
      PriceItem(name: 'Monthly contact lenses', category: ItemCategory.contactLens, price: 900),
      PriceItem(name: 'Polarised sunglasses', category: ItemCategory.sunglasses, price: 1800),
      PriceItem(name: 'Lens solution', category: ItemCategory.accessory, price: 250),
      PriceItem(name: 'Eye test', category: ItemCategory.service, price: 100),
    ],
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
      // Priya's birthday is always two days away, so the demo shows the Birthdays card.
      dob: switch (i) {
        0 => DateTime(1974, 8, 15),
        1 => DateTime(now.year - p.$3, now.month, now.day + 2),
        _ => null,
      },
      gender: p.$4,
      city: p.$5,
      address: i == 0 ? '14 Gandhi Nagar, near the post office' : '',
      createdAt: daysAgo(40 - i * 5),
    );
    customers.add(c);
    db.customers.put(c);
  }

  Prescription rx(
    int n,
    Customer c,
    int ago,
    EyePower r,
    EyePower l, {
    double? ipd = 62,
    String checkedBy = 'Self',
    RxSource source = RxSource.inShop,
  }) {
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
    rx(
      1,
      customers[0],
      400,
      const EyePower(sph: 1.00, cyl: -0.50, axis: 90, add: 2.00),
      const EyePower(sph: 1.25, cyl: -0.75, axis: 85, add: 2.00),
    ),
    rx(
      2,
      customers[0],
      3,
      const EyePower(sph: 1.25, cyl: -0.50, axis: 90, add: 2.25),
      const EyePower(sph: 1.50, cyl: -0.75, axis: 80, add: 2.25),
    ),
    rx(
      3,
      customers[1],
      10,
      const EyePower(sph: -2.00, cyl: -0.75, axis: 180, va: '6/6'),
      const EyePower(sph: -2.25, cyl: -0.50, axis: 170, va: '6/6'),
      source: RxSource.doctor,
    ),
    rx(4, customers[2], 1, const EyePower(sph: -0.75), const EyePower(sph: -1.00, cyl: -0.25, axis: 10)),
    rx(5, customers[3], 0, const EyePower(sph: 2.50, add: 2.75), const EyePower(sph: 2.75, add: 2.75)),
  ];
  for (final r in rxs) {
    db.prescriptions.put(r);
  }

  Bill bill(
    int n,
    Customer c,
    int ago,
    List<BillItem> items,
    List<Payment> pays,
    OrderStatus st, {
    String? rxId,
    double discount = 0,
  }) {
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
    bill(
      1,
      customers[0],
      400,
      const [
        BillItem(name: 'Metal frame', rate: 1200),
        BillItem(name: 'Progressive lens', category: ItemCategory.lens, qty: 2, rate: 1500),
      ],
      // Delivered a year ago, ₹1,000 never paid: a due on the demo's Home screen.
      [Payment(amount: 3200, date: daysAgo(400))],
      OrderStatus.delivered,
      rxId: 'rx1',
    ),
    bill(
      2,
      customers[0],
      3,
      const [
        BillItem(name: 'Titan rimless frame', rate: 2500),
        BillItem(name: 'Progressive blue-cut lens', category: ItemCategory.lens, qty: 2, rate: 2200),
      ],
      [Payment(amount: 3000, mode: PaymentMode.upi, date: daysAgo(3))],
      OrderStatus.inLab,
      rxId: 'rx2',
      discount: 400,
    ),
    bill(
      3,
      customers[1],
      10,
      const [
        BillItem(name: 'Acetate frame', rate: 1800),
        BillItem(name: 'Anti-glare lens', category: ItemCategory.lens, qty: 2, rate: 800),
        BillItem(name: 'Eye test', category: ItemCategory.service, rate: 100),
      ],
      [Payment(amount: 2000, date: daysAgo(10))],
      OrderStatus.ready,
      rxId: 'rx3',
    ),
    bill(
      4,
      customers[2],
      0,
      const [
        BillItem(name: 'Monthly contact lenses', category: ItemCategory.contactLens, qty: 2, rate: 900),
        BillItem(name: 'Lens solution 120ml', category: ItemCategory.accessory, rate: 350),
      ],
      [Payment(amount: 2150, mode: PaymentMode.upi, date: daysAgo(0))],
      OrderStatus.delivered,
    ),
    bill(
      5,
      customers[3],
      0,
      const [
        BillItem(name: 'Reading glasses', rate: 600),
        BillItem(name: 'Bifocal lens', category: ItemCategory.lens, qty: 2, rate: 700),
      ],
      [Payment(amount: 1000, date: daysAgo(0))],
      OrderStatus.ordered,
      rxId: 'rx5',
    ),
  ];
  for (final b in bills) {
    db.bills.put(b);
  }
}
