import 'parse.dart';

class ShopSettings {
  const ShopSettings({
    this.name = 'My Optical Shop',
    this.ownerName = '',
    this.phone = '',
    this.address = '',
    this.gstin = '',
    this.billPrefix = 'INV',
    this.rxPrefix = 'RX',
    this.terms = const ['Goods once sold will not be returned or exchanged.', 'Delivery within 3-5 working days.'],
    this.footer = 'Thank you! Visit again.',
  });

  final String name;
  final String ownerName;
  final String phone;
  final String address;
  final String gstin;
  final String billPrefix;
  final String rxPrefix;
  final List<String> terms;
  final String footer;

  ShopSettings copyWith({
    String? name,
    String? ownerName,
    String? phone,
    String? address,
    String? gstin,
    String? billPrefix,
    String? rxPrefix,
    List<String>? terms,
    String? footer,
  }) {
    return ShopSettings(
      name: name ?? this.name,
      ownerName: ownerName ?? this.ownerName,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      gstin: gstin ?? this.gstin,
      billPrefix: billPrefix ?? this.billPrefix,
      rxPrefix: rxPrefix ?? this.rxPrefix,
      terms: terms ?? this.terms,
      footer: footer ?? this.footer,
    );
  }

  Map<String, dynamic> toMap() => {
    'name': name,
    'ownerName': ownerName,
    'phone': phone,
    'address': address,
    'gstin': gstin,
    'billPrefix': billPrefix,
    'rxPrefix': rxPrefix,
    'terms': terms,
    'footer': footer,
  };

  factory ShopSettings.fromMap(Map<String, dynamic> m) => ShopSettings(
    name: str(m['name'], 'My Optical Shop'),
    ownerName: str(m['ownerName']),
    phone: str(m['phone']),
    address: str(m['address']),
    gstin: str(m['gstin']),
    billPrefix: str(m['billPrefix'], 'INV'),
    rxPrefix: str(m['rxPrefix'], 'RX'),
    terms: strings(m['terms']),
    footer: str(m['footer']),
  );
}
