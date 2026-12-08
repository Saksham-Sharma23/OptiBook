import 'dart:math';

import 'models/bill.dart';
import 'models/customer.dart';
import 'models/prescription.dart';
import 'repositories/repositories.dart';

// Test records for trying every screen in a signed-in dev shop (Settings → Testing,
// dev app only). Saved through the normal repositories, so they pass the same
// security rules and sync like real records.
//
// Mobile numbers start with 5: no Indian mobile number does, so tapping Call or
// WhatsApp on a test customer can never reach a real person.

/// Written in each test customer's private notes; "Remove test data" looks for it.
const kTestDataTag = 'Test record (Settings → Fill with test data)';

typedef TestDataCounts = ({int customers, int prescriptions, int bills});

/// Adds about 30 customers, 45 prescriptions and 35 bills covering every state the
/// screens can show. [progress] is told what is being saved.
Future<TestDataCounts> fillTestData({
  required CustomerRepository customers,
  required PrescriptionRepository prescriptions,
  required BillRepository bills,
  void Function(String step)? progress,
}) async {
  final r = Random(7);
  final now = DateTime.now();
  DateTime daysAgo(int d, [int hour = 11, int minute = 0]) => DateTime(now.year, now.month, now.day - d, hour, minute);
  T pick<T>(List<T> l) => l[r.nextInt(l.length)];

  // ------------------------------------------------------------------ customers
  progress?.call('Adding customers…');
  final made = <Customer>[];
  for (var i = 0; i < _people.length; i++) {
    final (name, age, gender, city) = _people[i];
    // Some customers have no mobile or no city: both are optional on the forms.
    final mobile = i % 9 == 4 ? '' : '5${(1000000000 + i * 7919 + 12345).toString().substring(1)}';
    final c = await customers.save(
      Customer(
        id: '',
        name: name,
        mobile: mobile,
        // Some give a date of birth (the age then follows from it), most just an age.
        dob: i % 4 == 1 ? DateTime(now.year - age - 1, 1 + i % 12, 1 + (i * 3) % 28) : null,
        age: age,
        gender: gender,
        city: i % 11 == 6 ? '' : city,
        address: i % 3 == 0 ? 'House ${10 + i}, Block ${String.fromCharCode(65 + i % 6)}' : '',
        notes: i % 5 == 0 ? '$kTestDataTag. Prefers thin lenses.' : kTestDataTag,
        createdAt: now,
      ),
    );
    made.add(c);
  }

  // ------------------------------------------------------------------ prescriptions
  progress?.call('Adding prescriptions…');
  final rxOf = <String, List<Prescription>>{};
  var rxCount = 0;
  Future<Prescription> addRx(
    Customer c,
    int ago,
    EyePower right,
    EyePower left, {
    RxType type = RxType.spectacle,
    RxSource source = RxSource.inShop,
    double? ipd,
    String remarks = '',
    String notes = '',
  }) async {
    final rx = await prescriptions.save(
      Prescription(
        id: '',
        rxNo: '',
        customerId: c.id,
        customerName: c.name,
        customerMobile: c.mobile,
        date: daysAgo(ago, 10 + ago % 8, (ago * 7) % 60),
        type: type,
        source: source,
        right: right,
        left: left,
        ipdDistance: ipd,
        ipdNear: ipd == null ? null : ipd - 3,
        checkedBy: source == RxSource.inShop ? pick(['Self', 'Arjun', 'Meena']) : '',
        doctorName: source == RxSource.doctor ? pick(['Dr. A. Gupta', 'Dr. S. Mehra', 'Dr. R. Iyer']) : '',
        remarks: remarks,
        notes: notes,
      ),
    );
    rxOf.putIfAbsent(c.id, () => []).add(rx);
    rxCount++;
    return rx;
  }

  for (var i = 0; i < made.length; i++) {
    final c = made[i];
    final age = _people[i].$2;
    final presbyopic = age >= 42;
    final add = presbyopic ? (1.0 + ((age - 42) ~/ 6) * 0.25).clamp(1.0, 3.0) : null;
    EyePower eye(double sph, {bool cyl = true}) => EyePower(
      sph: sph,
      cyl: cyl ? -0.25 * (1 + r.nextInt(6)) : null,
      axis: cyl ? 5 * (1 + r.nextInt(36)) : null,
      add: add,
      va: r.nextBool() ? '6/6' : '6/9',
    );
    final base = (r.nextInt(25) - 16) * 0.25; // −4.00 … +2.00
    final ipd = 58.0 + r.nextInt(10);
    switch (i % 6) {
      case 0: // two visits a year apart, so the profile shows a change in power
        await addRx(c, 380 + i, eye(base), eye(base - 0.25), ipd: ipd, remarks: 'Constant use');
        await addRx(c, i, eye(base - 0.5), eye(base - 0.5), ipd: ipd, remarks: 'Blue-cut, constant use');
      case 1: // a doctor's prescription
        await addRx(c, 20 + i, eye(base), eye(base, cyl: false), source: RxSource.doctor, ipd: ipd);
      case 2: // spherical only, no cylinder
        await addRx(c, 3 + i, eye(base, cyl: false), eye(base - 0.25, cyl: false), ipd: ipd);
      case 3: // contact lenses
        await addRx(
          c,
          45 + i,
          eye(base - 1, cyl: false),
          eye(base - 1.25, cyl: false),
          type: RxType.contactLens,
          remarks: 'Monthly disposable',
        );
      case 4: // three visits: a long history
        await addRx(c, 700, eye(base + 0.5), eye(base + 0.25), ipd: ipd);
        await addRx(c, 340, eye(base), eye(base), ipd: ipd);
        await addRx(c, 8, eye(base - 0.25), eye(base - 0.5), ipd: ipd, notes: 'Complains of night glare');
      default: // today, for the Home screen
        await addRx(c, 0, eye(base), eye(base - 0.75), ipd: ipd, remarks: 'Reading glasses only');
    }
    progress?.call('Adding prescriptions… $rxCount');
  }
  // A high-power case, for long values in the power grid.
  await addRx(
    made[2],
    1,
    const EyePower(sph: -11.5, cyl: -3.75, axis: 175, va: '6/18'),
    const EyePower(sph: -12.25, cyl: -4.0, axis: 5, va: '6/24'),
    ipd: 64,
    remarks: 'High index 1.74',
  );

  // ------------------------------------------------------------------ bills
  progress?.call('Adding bills…');
  var billCount = 0;
  Future<void> addBill(
    Customer c,
    int ago,
    List<BillItem> items,
    OrderStatus status, {
    List<(double share, int ago, PaymentMode mode)> pays = const [],
    double discount = 0,
    DiscountType discountType = DiscountType.flat,
    int pickupIn = 4,
    String notes = '',
  }) async {
    final draft = Bill(
      id: '',
      billNo: '',
      customerId: c.id,
      customerName: c.name,
      customerMobile: c.mobile,
      prescriptionId: rxOf[c.id]?.last.id,
      date: daysAgo(ago, 10 + ago % 9, (ago * 13) % 60),
      items: items,
      discountType: discountType,
      discountValue: discount,
      status: status,
      deliveryDate: daysAgo(ago - pickupIn, 17),
      terms: const ['Goods once sold will not be taken back.', 'Delivery in 3–5 working days.'],
      notes: notes,
    );
    final total = draft.total;
    var left = total;
    final payments = <Payment>[];
    for (final (share, payAgo, mode) in pays) {
      final amount = share >= 1 ? left : (total * share / 50).round() * 50.0;
      if (amount <= 0 || amount > left) continue;
      payments.add(Payment(amount: amount, mode: mode, date: daysAgo(payAgo, 12 + payAgo % 6)));
      left -= amount;
    }
    await bills.save(draft.copyWith(payments: payments));
    billCount++;
    if (billCount % 5 == 0) progress?.call('Adding bills… $billCount');
  }

  List<BillItem> glasses({bool progressive = false, bool premium = false}) => [
    BillItem(name: pick(_frames), category: ItemCategory.frame, rate: premium ? 4500 : pick([900.0, 1200, 1800, 2500])),
    BillItem(
      name: progressive ? 'Progressive blue-cut lens' : pick(_lenses),
      category: ItemCategory.lens,
      qty: 2,
      rate: progressive ? 3200 : pick([600.0, 900, 1400, 2200]),
    ),
  ];

  const cash = PaymentMode.cash, upi = PaymentMode.upi, card = PaymentMode.card;
  for (var i = 0; i < made.length; i++) {
    final c = made[i];
    final older = _people[i].$2 >= 42;
    switch (i % 8) {
      case 0: // delivered and fully paid, months ago
        await addBill(
          c,
          120 + i,
          glasses(progressive: older),
          OrderStatus.delivered,
          pays: [(0.5, 120 + i, upi), (1, 116 + i, cash)],
        );
      case 1: // made today, advance paid: today's sales and collection
        await addBill(c, 0, glasses(), OrderStatus.ordered, pays: [(0.5, 0, upi)]);
      case 2: // at the lab, nothing paid yet
        await addBill(
          c,
          2,
          glasses(progressive: older, premium: true),
          OrderStatus.inLab,
          discount: 10,
          discountType: DiscountType.percent,
        );
      case 3: // ready for pick-up, balance due
        await addBill(c, 5, glasses(), OrderStatus.ready, pays: [(0.4, 5, cash)], pickupIn: 3);
      case 4: // overdue pick-up (the date has passed)
        await addBill(
          c,
          15,
          glasses(),
          OrderStatus.ready,
          pays: [(0.3, 15, card)],
          pickupIn: 4,
          notes: 'Called twice, no answer',
        );
      case 5: // eye test and accessories only, paid at once
        await addBill(
          c,
          1,
          [
            const BillItem(name: 'Eye test', category: ItemCategory.service, rate: 200),
            BillItem(name: pick(_accessories), category: ItemCategory.accessory, qty: 2, rate: 150),
          ],
          OrderStatus.delivered,
          pays: [(1, 1, cash)],
        );
      case 6: // contact lenses and solution, flat discount, paid in three parts
        await addBill(
          c,
          30 + i,
          [
            const BillItem(
              name: 'Monthly contact lenses (6 pack)',
              category: ItemCategory.contactLens,
              qty: 2,
              rate: 1450,
            ),
            const BillItem(name: 'Lens solution 360 ml', category: ItemCategory.accessory, rate: 450),
          ],
          OrderStatus.delivered,
          discount: 150,
          pays: [(0.3, 30 + i, upi), (0.3, 25 + i, cash), (1, 20 + i, upi)],
        );
      default: // sunglasses, delivered but still owing (an old due)
        await addBill(
          c,
          60 + i,
          [
            BillItem(name: pick(_sunglasses), category: ItemCategory.sunglasses, rate: 3800),
            const BillItem(name: 'Hard case', category: ItemCategory.accessory, rate: 250),
          ],
          OrderStatus.delivered,
          pays: [(0.5, 60 + i, card)],
        );
    }
  }
  // Second visits, so customers have several bills.
  for (final i in [0, 4, 9, 16, 22]) {
    await addBill(made[i], 1, glasses(), OrderStatus.inLab, pays: [(0.5, 1, upi)]);
  }
  // A long bill (many items), to test scrolling, the PDF and the item limit.
  await addBill(
    made[1],
    0,
    [
      for (var k = 0; k < 14; k++)
        BillItem(
          name: '${_frames[k % _frames.length]} (family order ${k + 1})',
          category: k.isEven ? ItemCategory.frame : ItemCategory.lens,
          qty: 1 + k % 2,
          rate: 800.0 + k * 100,
        ),
    ],
    OrderStatus.ordered,
    discount: 1000,
    pays: [(0.25, 0, cash), (0.25, 0, upi)],
    notes: 'School order for the whole family',
  );

  return (customers: made.length, prescriptions: rxCount, bills: billCount);
}

/// Moves every test customer (and their prescriptions and bills) to the Trash.
/// Reads from the server, so it needs internet. Returns how many customers.
Future<int> removeTestData(CustomerRepository customers) async {
  final all = await customers.all();
  final test = all.where((c) => c.notes.startsWith(kTestDataTag)).toList();
  for (final c in test) {
    await customers.delete(c.id);
  }
  return test.length;
}

// (name, age, gender, city). Includes names that start alike (Ram…), for search.
const _people = [
  ('Ramesh Kumar', 52, 'M', 'Delhi'),
  ('Priya Sharma', 28, 'F', 'Gurugram'),
  ('Amit Verma', 35, 'M', 'Noida'),
  ('Sunita Devi', 61, 'F', 'Delhi'),
  ('Rahul Mehta', 19, 'M', 'Faridabad'),
  ('Ramya Iyer', 33, 'F', 'Bengaluru'),
  ('Ram Prakash Gupta', 67, 'M', 'Ghaziabad'),
  ('Neha Singh', 24, 'F', 'Noida'),
  ('Vikram Chauhan', 45, 'M', 'Gurugram'),
  ('Anjali Kapoor', 39, 'F', 'Delhi'),
  ('Mohammed Irfan', 50, 'M', 'Meerut'),
  ('Kavita Joshi', 56, 'F', 'Dehradun'),
  ('Arjun Reddy', 30, 'M', 'Hyderabad'),
  ('Pooja Agarwal', 42, 'F', 'Jaipur'),
  ('Suresh Yadav', 58, 'M', 'Rewari'),
  ('Divya Nair', 27, 'F', 'Kochi'),
  ('Harpreet Kaur', 48, 'F', 'Chandigarh'),
  ('Deepak Malhotra', 63, 'M', 'Delhi'),
  ('Sneha Patil', 22, 'F', 'Pune'),
  ('Manoj Tiwari', 44, 'M', 'Lucknow'),
  ('Aarav Bansal', 9, 'M', 'Noida'),
  ('Fatima Sheikh', 36, 'F', 'Delhi'),
  ('Gopal Krishnan', 71, 'M', 'Chennai'),
  ('Ritu Saxena', 47, 'F', 'Ghaziabad'),
  ('Sanjay Dutt Sharma', 54, 'M', 'Faridabad'),
  ('Meenakshi Sundaram', 65, 'F', 'Madurai'),
  ('Karan Johar Singh', 31, 'M', 'Gurugram'),
  ('Lakshmi Narayan', 77, 'M', 'Delhi'),
  ('Ishita Bose', 26, 'F', 'Kolkata'),
  ('Balwinder Singh Dhillon', 59, 'M', 'Ludhiana'),
];

const _frames = [
  'Titan rimless frame',
  'Ray-Ban RB5154',
  'Lenskart Air full rim',
  'Fastrack kids frame',
  'Vogue cat-eye frame',
  'Carrera aviator frame',
  'Titanium half rim',
];
const _lenses = [
  'Single vision lens',
  'Blue-cut single vision',
  'Anti-glare lens',
  'Photochromic lens',
  'Bifocal lens (KT)',
];
const _sunglasses = ['Ray-Ban Wayfarer', 'Oakley Holbrook', 'Fastrack polarised'];
const _accessories = ['Microfibre cloth', 'Lens cleaning spray', 'Spectacle chain'];
