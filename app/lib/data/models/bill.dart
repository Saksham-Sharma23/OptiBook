import 'dart:convert';
import 'dart:math';

import '../search.dart';
import 'parse.dart';

/// Search keywords of a bill or prescription: the customer's name and mobile, and its number.
/// Also used to patch copies when a customer is renamed or a number becomes permanent.
List<String> billKeywords(String customerName, String customerMobile, String number) =>
    searchKeywords(names: [customerName], mobiles: [customerMobile], numbers: [number]);

/// Numbers given while offline look like `INV-T-7F3K` until the real one is assigned.
final _temporaryNumber = RegExp(r'-T-[A-Z0-9]{4}$');
bool isTemporaryNumber(String number) => _temporaryNumber.hasMatch(number);

/// `yyyy-MM-dd` key used to query bills by day.
String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Limits enforced by the security rules (firebase/firestore.rules, billOk); the
/// forms check them first so a save is never silently rejected.
const kMaxBillItems = 100;
const kMaxBillPayments = 50;
const kMaxBillTotal = 100000000.0;

/// The fields a person edits on a bill. Changing any of them bumps [Bill.version], so an
/// edit made from an out-of-date copy (another phone changed the bill first) is refused
/// by the cloud instead of silently undoing the other change. Payments are not among
/// them: each payment is stored under its own id, so two phones can add payments to
/// the same bill at once and both are kept. Keep in step with billEditKeys() in
/// firebase/firestore.rules.
const kBillEditFields = [
  'customerId',
  'prescriptionId',
  'date',
  'items',
  'discountType',
  'discountValue',
  'status',
  'deliveryDate',
  'terms',
  'notes',
];

const _idChars = 'abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
final _random = Random.secure();

/// A new payment id, unique enough that two phones never pick the same one.
String newPaymentId() => List.generate(12, (_) => _idChars[_random.nextInt(_idChars.length)]).join();

enum ItemCategory {
  frame('Frame'),
  lens('Lens'),
  contactLens('Contact lens'),
  sunglasses('Sunglasses'),
  accessory('Accessory'),
  service('Service');

  const ItemCategory(this.label);
  final String label;
}

enum OrderStatus {
  ordered('Ordered'),
  inLab('In lab'),
  ready('Ready'),
  delivered('Delivered');

  const OrderStatus(this.label);
  final String label;
}

enum PaymentMode {
  cash('Cash'),
  upi('UPI'),
  card('Card');

  const PaymentMode(this.label);
  final String label;
}

enum DiscountType { flat, percent }

class BillItem {
  const BillItem({required this.name, this.category = ItemCategory.frame, this.qty = 1, required this.rate});

  final String name;
  final ItemCategory category;
  final int qty;
  final double rate;

  double get amount => qty * rate;

  Map<String, dynamic> toMap() => {'name': name, 'category': category.name, 'qty': qty, 'rate': rate};

  factory BillItem.fromMap(Map<String, dynamic> m) => BillItem(
    name: str(m['name']),
    category: enumOr(ItemCategory.values, m['category'], ItemCategory.frame),
    qty: intOr(m['qty'], 1),
    rate: numOr(m['rate']),
  );
}

class Payment {
  Payment({String? id, required this.amount, this.mode = PaymentMode.cash, required this.date})
    : id = id ?? newPaymentId();

  /// Key of this payment in the bill's `payments` map.
  final String id;
  final double amount;
  final PaymentMode mode;
  final DateTime date;

  /// Stored under [id], so the id itself isn't repeated inside.
  Map<String, dynamic> toMap() => {'amount': amount, 'mode': mode.name, 'date': date.toIso8601String()};

  factory Payment.fromMap(String id, Map<String, dynamic> m) => Payment(
    id: id,
    amount: numOr(m['amount']),
    mode: enumOr(PaymentMode.values, m['mode'], PaymentMode.cash),
    // A payment with no readable date still counts towards the balance.
    date: dateOrNull(m['date']) ?? DateTime.fromMillisecondsSinceEpoch(0),
  );

  /// Payments stored as `{id: payment}` (now), or as a list (bills saved before
  /// payment ids). List entries get ids from their position, so every phone reading
  /// the same old bill gives them the same ids. Oldest first.
  static List<Payment> listFrom(Object? stored) {
    final out = <Payment>[];
    if (stored is Map) {
      for (final e in stored.entries) {
        final m = mapOrNull(e.value);
        if (m != null) out.add(Payment.fromMap('${e.key}', m));
      }
    } else {
      final list = maps(stored);
      for (var i = 0; i < list.length; i++) {
        out.add(Payment.fromMap('p$i', list[i]));
      }
    }
    return out..sort((a, b) => a.date != b.date ? a.date.compareTo(b.date) : a.id.compareTo(b.id));
  }
}

class Bill {
  const Bill({
    required this.id,
    required this.billNo,
    required this.customerId,
    required this.customerName,
    required this.customerMobile,
    this.prescriptionId,
    required this.date,
    this.items = const [],
    this.discountType = DiscountType.flat,
    this.discountValue = 0,
    this.payments = const [],
    this.status = OrderStatus.ordered,
    this.deliveryDate,
    this.terms = const [],
    this.notes = '',
    this.version = 0,
  });

  final String id;
  final String billNo;
  final String customerId;
  final String customerName;
  final String customerMobile;
  final String? prescriptionId;
  final DateTime date;
  final List<BillItem> items;
  final DiscountType discountType;
  final double discountValue;
  final List<Payment> payments;
  final OrderStatus status;
  final DateTime? deliveryDate;
  final List<String> terms;
  final String notes; // private

  /// Goes up by one with every edit of the [kBillEditFields] (see there).
  final int version;

  double get subtotal => items.fold(0, (s, i) => s + i.amount);

  /// Saved offline; the permanent number is assigned once back online.
  bool get hasTemporaryNumber => isTemporaryNumber(billNo);

  double get discountAmount {
    final d = discountType == DiscountType.percent ? subtotal * discountValue / 100 : discountValue;
    return d.clamp(0, subtotal).toDouble();
  }

  double get total => subtotal - discountAmount;
  double get paid => payments.fold(0, (s, p) => s + p.amount);
  double get balance => total - paid;

  /// Money still to collect. Before delivery that's what the customer pays at
  /// pick-up; see [isDue] for money owed.
  bool get hasDue => balance > 0.009;

  /// Delivered: the order is done and this record is its bill.
  bool get isBilled => status == OrderStatus.delivered;

  /// A bill not fully paid: the customer took the order and still owes money.
  /// (A balance on an order not yet delivered is paid at pick-up, not owed.)
  bool get isDue => isBilled && hasDue;

  /// Has a price: an order can be saved before its prices are known.
  bool get priced => total > 0.009;

  /// Paid, Partly paid or Unpaid, as stamped on the bill (No price yet before
  /// any price is entered).
  String get paymentLabel =>
      !priced ? 'No price yet' : (!hasDue ? 'Paid' : (paid > 0.009 ? 'Partly paid' : 'Unpaid'));

  /// Words this bill can be found by (see search.dart).
  List<String> get keywords => billKeywords(customerName, customerMobile, billNo);

  bool matches(String query) => keywordsMatch(keywords, query);

  Bill copyWith({
    String? customerId,
    String? customerName,
    String? customerMobile,
    String? Function()? prescriptionId,
    DateTime? date,
    List<BillItem>? items,
    DiscountType? discountType,
    double? discountValue,
    List<Payment>? payments,
    OrderStatus? status,
    DateTime? Function()? deliveryDate,
    List<String>? terms,
    String? notes,
  }) {
    return Bill(
      id: id,
      billNo: billNo,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      customerMobile: customerMobile ?? this.customerMobile,
      prescriptionId: prescriptionId != null ? prescriptionId() : this.prescriptionId,
      date: date ?? this.date,
      items: items ?? this.items,
      discountType: discountType ?? this.discountType,
      discountValue: discountValue ?? this.discountValue,
      payments: payments ?? this.payments,
      status: status ?? this.status,
      deliveryDate: deliveryDate != null ? deliveryDate() : this.deliveryDate,
      terms: terms ?? this.terms,
      notes: notes ?? this.notes,
      version: version,
    );
  }

  Map<String, dynamic> toMap() => {
    'billNo': billNo,
    'customerId': customerId,
    'customerName': customerName,
    'customerMobile': customerMobile,
    'prescriptionId': prescriptionId,
    'date': date.toIso8601String(),
    'items': items.map((i) => i.toMap()).toList(),
    'discountType': discountType.name,
    'discountValue': discountValue,
    'payments': {for (final p in payments) p.id: p.toMap()},
    'status': status.name,
    'deliveryDate': deliveryDate?.toIso8601String(),
    'terms': terms,
    'notes': notes,
    'version': version,
    // Derived fields stored so the backend can query without loading every bill.
    'total': total,
    'balance': balance,
    'hasDue': hasDue,
    'dateDay': dayKey(date),
    'paymentDays': payments.map((p) => dayKey(p.date)).toSet().toList(),
    'keywords': keywords,
  };

  /// Created on [day] or received a payment on [day].
  bool activeOn(DateTime day) {
    final k = dayKey(day);
    return dayKey(date) == k || payments.any((p) => dayKey(p.date) == k);
  }

  bool get isOpenOrder => status == OrderStatus.ordered || status == OrderStatus.inLab || status == OrderStatus.ready;

  /// Reads a stored bill. Throws [BadRecord] only if it has no customer or date;
  /// anything else wrong or unknown falls back to a default.
  factory Bill.fromMap(String id, Map<String, dynamic> m) {
    final customerId = str(m['customerId']);
    if (customerId.isEmpty) throw BadRecord('Bill $id has no customer');
    return Bill(
      id: id,
      billNo: str(m['billNo']),
      customerId: customerId,
      customerName: str(m['customerName']),
      customerMobile: str(m['customerMobile']),
      prescriptionId: strOrNull(m['prescriptionId']),
      date: requiredDate(m['date'], 'Bill $id'),
      items: readEach(maps(m['items']), BillItem.fromMap),
      discountType: enumOr(DiscountType.values, m['discountType'], DiscountType.flat),
      discountValue: numOr(m['discountValue']),
      payments: Payment.listFrom(m['payments']),
      // An unknown status (from a newer app) shows as Ordered here, but is never
      // written back unless someone changes it: saving sends only changed fields.
      status: enumOr(OrderStatus.values, m['status'], OrderStatus.ordered),
      deliveryDate: dateOrNull(m['deliveryDate']),
      terms: strings(m['terms']),
      notes: str(m['notes']),
      version: intOr(m['version']),
    );
  }
}

/// What changed between the copy a screen started from ([original]) and the bill it
/// wants to save ([next]). Saving writes only this, so a change from one phone never
/// rewrites what another phone changed in the meantime (see [kBillEditFields]).
class BillPatch {
  BillPatch._(this.fields, this.added, this.removed, this.version);

  /// Changed top-level fields, as stored by [Bill.toMap] (model form, ISO dates).
  final Map<String, Object?> fields;

  /// Payments to store under their ids, and ids of payments to remove.
  final List<Payment> added;
  final List<String> removed;

  /// The version to write: one more than [original]'s if an edit field changed,
  /// otherwise null (leave it alone).
  final int? version;

  bool get isEmpty => fields.isEmpty && added.isEmpty && removed.isEmpty;

  factory BillPatch(Bill original, Bill next) {
    final before = original.toMap();
    final after = next.toMap();
    final fields = <String, Object?>{};
    for (final k in [...kBillEditFields, 'customerName', 'customerMobile', 'keywords', 'dateDay']) {
      if (jsonEncode(before[k]) != jsonEncode(after[k])) fields[k] = after[k];
    }
    final oldIds = {for (final p in original.payments) p.id};
    final newIds = {for (final p in next.payments) p.id};
    final edited = fields.keys.any(kBillEditFields.contains);
    return BillPatch._(
      fields,
      [
        for (final p in next.payments)
          if (!oldIds.contains(p.id)) p,
      ],
      [
        for (final id in oldIds)
          if (!newIds.contains(id)) id,
      ],
      edited ? original.version + 1 : null,
    );
  }

  /// [current] (the latest stored copy) with this patch applied: what the cloud will
  /// hold once the write lands. Payments added elsewhere in the meantime are kept.
  Bill applyTo(Bill current) {
    final m = current.toMap()..addAll(fields);
    final payments = {for (final p in current.payments) p.id: p}
      ..removeWhere((id, _) => removed.contains(id))
      ..addAll({for (final p in added) p.id: p});
    m['payments'] = {for (final p in payments.values) p.id: p.toMap()};
    if (version != null) m['version'] = version;
    return Bill.fromMap(current.id, m);
  }
}

/// The derived fields stored with a bill (see [Bill.toMap]) differ from what its own
/// items and payments add up to. Happens when two phones changed it at the same time;
/// [stored] is the raw document in model form.
bool billTotalsStale(Bill b, Map<String, dynamic> stored) {
  bool off(Object? v, double want) {
    final n = numOrNull(v);
    return n == null || (n - want).abs() > 0.009;
  }

  final days = {for (final p in b.payments) dayKey(p.date)};
  final storedDays = strings(stored['paymentDays']).toSet();
  return off(stored['total'], b.total) ||
      off(stored['balance'], b.balance) ||
      stored['hasDue'] != b.hasDue ||
      days.length != storedDays.length ||
      !storedDays.containsAll(days);
}

/// The bill was edited elsewhere after this copy was loaded (demo and tests only; the
/// cloud refuses such a write with permission-denied, reported by WriteTracker).
class BillConflict implements Exception {
  const BillConflict();

  @override
  String toString() => 'This bill was changed on another phone. Open it again and redo your change.';
}
