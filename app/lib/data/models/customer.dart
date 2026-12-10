import '../search.dart';
import 'parse.dart';

/// A shop customer. One profile holds all of a person's prescriptions and bills.
class Customer {
  const Customer({
    required this.id,
    required this.name,
    required this.mobile,
    this.altMobile = '',
    this.age,
    this.dob,
    this.gender = '',
    this.city = '',
    this.address = '',
    this.notes = '',
    required this.createdAt,
  });

  final String id;
  final String name;
  final String mobile;
  final String altMobile;

  /// Age as typed. When [dob] is known, use [ageNow] instead: it stays right as years pass.
  final int? age;

  /// Date of birth (date only), if the customer gave it.
  final DateTime? dob;
  final String gender; // 'M' | 'F' | 'O' | ''
  final String city;
  final String address;
  final String notes;
  final DateTime createdAt;

  /// Age today: worked out from the date of birth when known, else as typed.
  int? get ageNow => dob == null ? age : ageOn(dob!, DateTime.now());

  String get genderLabel => kGenderLabels[gender] ?? '';

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }

  /// Words this customer can be found by (see search.dart).
  List<String> get keywords => searchKeywords(names: [name, city], mobiles: [mobile, altMobile]);

  bool matches(String query) => keywordsMatch(keywords, query);

  Customer copyWith({
    String? name,
    String? mobile,
    String? altMobile,
    int? age,
    bool clearAge = false,
    DateTime? dob,
    bool clearDob = false,
    String? gender,
    String? city,
    String? address,
    String? notes,
  }) {
    return Customer(
      id: id,
      name: name ?? this.name,
      mobile: mobile ?? this.mobile,
      altMobile: altMobile ?? this.altMobile,
      age: clearAge ? null : (age ?? this.age),
      dob: clearDob ? null : (dob ?? this.dob),
      gender: gender ?? this.gender,
      city: city ?? this.city,
      address: address ?? this.address,
      notes: notes ?? this.notes,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toMap() => {
    'name': name,
    'nameLower': name.toLowerCase(),
    'mobile': mobile,
    'altMobile': altMobile,
    // Also kept current when the date of birth is known, for the export and older app versions.
    'age': ageNow,
    // Left out when not given, so customers without one save under security
    // rules that predate the field. (Clearing a saved one: see the repository.)
    if (dob != null) 'dob': dobKey(dob!),
    // Day and month only ("03-14"), so the next few days' birthdays can be asked for
    // in one query. Left out without a date of birth, like `dob`.
    if (dob != null) 'birthday': birthdayKey(dob!),
    'gender': gender,
    'city': city,
    'address': address,
    'notes': notes,
    'createdAt': createdAt.toIso8601String(),
    'keywords': keywords,
  };

  factory Customer.fromMap(String id, Map<String, dynamic> m) => Customer(
    id: id,
    name: str(m['name']),
    mobile: str(m['mobile']),
    altMobile: str(m['altMobile']),
    age: intOrNull(m['age']),
    dob: m['dob'] is String && (m['dob'] as String).isNotEmpty ? DateTime.tryParse(m['dob'] as String) : null,
    gender: str(m['gender']),
    city: str(m['city']),
    address: str(m['address']),
    notes: str(m['notes']),
    // Missing for a moment on a brand-new record, and on some very old ones.
    createdAt: dateOrNull(m['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0),
  );
}

const kGenderLabels = {'M': 'Male', 'F': 'Female', 'O': 'Other'};

/// Whole years from [dob] to [day].
int ageOn(DateTime dob, DateTime day) {
  var years = day.year - dob.year;
  if (day.month < dob.month || (day.month == dob.month && day.day < dob.day)) years--;
  return years < 0 ? 0 : years;
}

/// A birthday as stored and looked up: "03-14" (month-day), the same every year.
String birthdayKey(DateTime d) => '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// A date of birth as stored: "1992-03-14". A plain date, not a timestamp, so
/// no time zone can move a birthday to the day before.
String dobKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
