import '../../core/format.dart';
import 'bill.dart';
import 'customer.dart';
import 'parse.dart';
import 'prescription.dart';

/// Deleted records wait here this long, then are removed for good.
const kTrashKeep = Duration(days: 30);

/// The collections a record can be trashed from.
const kTrashCollections = ['customers', 'prescriptions', 'bills'];

/// A deleted customer, prescription or bill, restorable until it is purged.
///
/// Records deleted together share a [groupId] and are restored together: deleting
/// a customer also moves their prescriptions and bills, in the customer's group.
class TrashEntry {
  const TrashEntry({
    required this.id,
    required this.collection,
    required this.groupId,
    required this.title,
    this.subtitle = '',
    required this.deletedAt,
    this.data = const {},
  });

  /// The record's own id (it gets it back when restored).
  final String id;

  /// 'customers' | 'prescriptions' | 'bills'.
  final String collection;

  /// The id of the record the delete started from.
  final String groupId;

  /// What the Trash list shows, e.g. "INV-0042 · Ramesh Kumar".
  final String title;
  final String subtitle;
  final DateTime deletedAt;

  /// The record as it was stored, in model-map form (dates as ISO strings).
  final Map<String, dynamic> data;

  /// The record the delete started from (the others in its group came with it).
  bool get isGroupLead => id == groupId;

  DateTime get purgeOn => deletedAt.add(kTrashKeep);

  /// For a bill or prescription: whose it is.
  String? get customerId => collection == 'customers' ? id : strOrNull(data['customerId']);
}

/// One row in the Trash screen: a lead record and what was deleted with it.
class TrashGroup {
  const TrashGroup(this.lead, this.entries);
  final TrashEntry lead;
  final List<TrashEntry> entries;

  String get id => lead.groupId;
  int count(String collection) => entries.where((e) => e.collection == collection && !identical(e, lead)).length;

  /// Groups entries by [TrashEntry.groupId], newest first.
  static List<TrashGroup> of(List<TrashEntry> entries) {
    final byGroup = <String, List<TrashEntry>>{};
    for (final e in entries) {
      (byGroup[e.groupId] ??= []).add(e);
    }
    final groups = [
      for (final list in byGroup.values)
        TrashGroup(list.firstWhere((e) => e.isGroupLead, orElse: () => list.first), list),
    ];
    return groups..sort((a, b) => b.lead.deletedAt.compareTo(a.lead.deletedAt));
  }
}

/// What the Trash shows for a record of [collection] with this model map.
/// An unreadable record can still be deleted and restored; it just gets a plain label.
({String title, String subtitle}) trashLabel(String collection, String id, Map<String, dynamic> m) {
  try {
    return _label(collection, id, m);
  } on BadRecord {
    return (title: 'Damaged record', subtitle: id);
  }
}

({String title, String subtitle}) _label(String collection, String id, Map<String, dynamic> m) {
  switch (collection) {
    case 'customers':
      final c = Customer.fromMap(id, m);
      return (title: c.name, subtitle: c.mobile);
    case 'prescriptions':
      final r = Prescription.fromMap(id, m);
      return (title: '${r.rxNo} · ${r.customerName}', subtitle: 'Prescription of ${formatDate(r.date)}');
    default:
      final b = Bill.fromMap(id, m);
      return (title: '${b.billNo} · ${b.customerName}', subtitle: 'Bill of ${formatDate(b.date)} · ${money(b.total)}');
  }
}

/// Search keywords for a record of [collection] with this model map.
List<String> keywordsOf(String collection, String id, Map<String, dynamic> m) {
  try {
    return switch (collection) {
      'customers' => Customer.fromMap(id, m).keywords,
      'prescriptions' => Prescription.fromMap(id, m).keywords,
      _ => Bill.fromMap(id, m).keywords,
    };
  } on BadRecord {
    return const [];
  }
}
