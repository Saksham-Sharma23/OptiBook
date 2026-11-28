import '../search.dart';

/// A shop customer. One profile holds all of a person's prescriptions and bills.
class Customer {
  const Customer({
    required this.id,
    required this.name,
    required this.mobile,
    this.altMobile = '',
    this.age,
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
  final int? age;
  final String gender; // 'M' | 'F' | 'O' | ''
  final String city;
  final String address;
  final String notes;
  final DateTime createdAt;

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
        'age': age,
        'gender': gender,
        'city': city,
        'address': address,
        'notes': notes,
        'createdAt': createdAt.toIso8601String(),
        'keywords': keywords,
      };

  factory Customer.fromMap(String id, Map<String, dynamic> m) => Customer(
        id: id,
        name: m['name'] as String? ?? '',
        mobile: m['mobile'] as String? ?? '',
        altMobile: m['altMobile'] as String? ?? '',
        age: m['age'] as int?,
        gender: m['gender'] as String? ?? '',
        city: m['city'] as String? ?? '',
        address: m['address'] as String? ?? '',
        notes: m['notes'] as String? ?? '',
        createdAt: DateTime.parse(m['createdAt'] as String),
      );
}
