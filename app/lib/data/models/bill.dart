import '../search.dart';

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
  const BillItem({
    required this.name,
    this.category = ItemCategory.frame,
    this.qty = 1,
    required this.rate,
  });

  final String name;
  final ItemCategory category;
  final int qty;
  final double rate;

  double get amount => qty * rate;

  Map<String, dynamic> toMap() =>
      {'name': name, 'category': category.name, 'qty': qty, 'rate': rate};

  factory BillItem.fromMap(Map<String, dynamic> m) => BillItem(
        name: m['name'] as String,
        category: ItemCategory.values.byName(m['category'] as String? ?? 'frame'),
        qty: m['qty'] as int? ?? 1,
        rate: (m['rate'] as num).toDouble(),
      );
}

class Payment {
  const Payment({required this.amount, this.mode = PaymentMode.cash, required this.date});

  final double amount;
  final PaymentMode mode;
  final DateTime date;

  Map<String, dynamic> toMap() =>
      {'amount': amount, 'mode': mode.name, 'date': date.toIso8601String()};

  factory Payment.fromMap(Map<String, dynamic> m) => Payment(
        amount: (m['amount'] as num).toDouble(),
        mode: PaymentMode.values.byName(m['mode'] as String? ?? 'cash'),
        date: DateTime.parse(m['date'] as String),
      );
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
  bool get hasDue => balance > 0.009;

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
        'payments': payments.map((p) => p.toMap()).toList(),
        'status': status.name,
        'deliveryDate': deliveryDate?.toIso8601String(),
        'terms': terms,
        'notes': notes,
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

  factory Bill.fromMap(String id, Map<String, dynamic> m) => Bill(
        id: id,
        billNo: m['billNo'] as String? ?? '',
        customerId: m['customerId'] as String,
        customerName: m['customerName'] as String? ?? '',
        customerMobile: m['customerMobile'] as String? ?? '',
        prescriptionId: m['prescriptionId'] as String?,
        date: DateTime.parse(m['date'] as String),
        items: [
          for (final i in m['items'] as List? ?? const []) BillItem.fromMap(i as Map<String, dynamic>)
        ],
        discountType: DiscountType.values.byName(m['discountType'] as String? ?? 'flat'),
        discountValue: (m['discountValue'] as num? ?? 0).toDouble(),
        payments: [
          for (final p in m['payments'] as List? ?? const []) Payment.fromMap(p as Map<String, dynamic>)
        ],
        status: OrderStatus.values.byName(m['status'] as String? ?? 'ordered'),
        deliveryDate:
            m['deliveryDate'] == null ? null : DateTime.parse(m['deliveryDate'] as String),
        terms: List<String>.from(m['terms'] as List? ?? const []),
        notes: m['notes'] as String? ?? '',
      );
}
