import 'bill.dart' show ItemCategory;
import 'parse.dart';

/// Most entries on the price list (the security rules allow this many).
const kMaxPriceItems = 200;

/// One line of the shop's price list: something it sells, and its usual price.
class PriceItem {
  const PriceItem({required this.name, this.category = ItemCategory.frame, this.price = 0});

  final String name;
  final ItemCategory category;

  /// The usual price in rupees; 0 when not set.
  final double price;

  Map<String, dynamic> toMap() => {'name': name, 'category': category.name, 'price': price};

  factory PriceItem.fromMap(Map<String, dynamic> m) => PriceItem(
    name: str(m['name']),
    category: enumOr(ItemCategory.values, m['category'], ItemCategory.frame),
    price: numOr(m['price']),
  );

  /// The list as stored: entries without a name are dropped.
  static List<PriceItem> listFrom(Object? stored) =>
      [for (final m in maps(stored)) PriceItem.fromMap(m)].where((i) => i.name.trim().isNotEmpty).toList();
}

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
    this.priceList = const [],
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

  /// The shop's usual prices (☰ → Price list). Saved on its own, with
  /// [SettingsRepository.savePriceList], never by [toMap].
  final List<PriceItem> priceList;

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
    List<PriceItem>? priceList,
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
      priceList: priceList ?? this.priceList,
    );
  }

  /// The shop's details, as saved from Shop details. The price list is left out:
  /// it is saved on its own, so saving one never overwrites the other.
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
    priceList: PriceItem.listFrom(m['priceList']),
  );
}
