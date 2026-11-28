import '../search.dart';
import 'bill.dart' show billKeywords, isTemporaryNumber;

/// Power values for one eye. Null means "not entered".
class EyePower {
  const EyePower({this.sph, this.cyl, this.axis, this.add, this.va = ''});

  final double? sph;
  final double? cyl;
  final int? axis;
  final double? add;
  final String va; // visual acuity, e.g. 6/6

  bool get isEmpty => sph == null && cyl == null && axis == null && add == null && va.isEmpty;

  EyePower copyWith({
    double? Function()? sph,
    double? Function()? cyl,
    int? Function()? axis,
    double? Function()? add,
    String? va,
  }) {
    return EyePower(
      sph: sph != null ? sph() : this.sph,
      cyl: cyl != null ? cyl() : this.cyl,
      axis: axis != null ? axis() : this.axis,
      add: add != null ? add() : this.add,
      va: va ?? this.va,
    );
  }

  Map<String, dynamic> toMap() => {'sph': sph, 'cyl': cyl, 'axis': axis, 'add': add, 'va': va};

  factory EyePower.fromMap(Map<String, dynamic>? m) => m == null
      ? const EyePower()
      : EyePower(
          sph: (m['sph'] as num?)?.toDouble(),
          cyl: (m['cyl'] as num?)?.toDouble(),
          axis: m['axis'] as int?,
          add: (m['add'] as num?)?.toDouble(),
          va: m['va'] as String? ?? '',
        );
}

enum RxType {
  spectacle('Spectacles'),
  contactLens('Contact lens');

  const RxType(this.label);
  final String label;
}

enum RxSource {
  inShop('Tested in shop'),
  doctor('Doctor prescription');

  const RxSource(this.label);
  final String label;
}

class Prescription {
  const Prescription({
    required this.id,
    required this.rxNo,
    required this.customerId,
    required this.customerName,
    required this.customerMobile,
    required this.date,
    this.type = RxType.spectacle,
    this.source = RxSource.inShop,
    this.right = const EyePower(),
    this.left = const EyePower(),
    this.ipdDistance,
    this.ipdNear,
    this.checkedBy = '',
    this.doctorName = '',
    this.remarks = '',
    this.notes = '',
    this.photoPaths = const [],
  });

  final String id;
  final String rxNo;
  final String customerId;
  // Denormalised so lists and search work without joins (Firestore friendly).
  final String customerName;
  final String customerMobile;
  final DateTime date;
  final RxType type;
  final RxSource source;
  final EyePower right; // OD
  final EyePower left; // OS
  final double? ipdDistance;
  final double? ipdNear;
  final String checkedBy;
  final String doctorName;
  final String remarks; // printed on the Rx
  final String notes; // private, never printed
  final List<String> photoPaths; // local paths now, storage URLs later

  bool get hasPower => !right.isEmpty || !left.isEmpty;

  /// Saved offline; the permanent number is assigned once back online.
  bool get hasTemporaryNumber => isTemporaryNumber(rxNo);

  /// Photos still only on the phone that took them (not yet in Google Drive).
  List<String> get localPhotos => photoPaths.where((p) => !p.startsWith('drive:') && !p.startsWith('http')).toList();

  /// Words this prescription can be found by (see search.dart).
  List<String> get keywords => billKeywords(customerName, customerMobile, rxNo);

  bool matches(String query) => keywordsMatch(keywords, query);

  Prescription copyWith({
    String? customerId,
    String? customerName,
    String? customerMobile,
    DateTime? date,
    RxType? type,
    RxSource? source,
    EyePower? right,
    EyePower? left,
    double? Function()? ipdDistance,
    double? Function()? ipdNear,
    String? checkedBy,
    String? doctorName,
    String? remarks,
    String? notes,
    List<String>? photoPaths,
  }) {
    return Prescription(
      id: id,
      rxNo: rxNo,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      customerMobile: customerMobile ?? this.customerMobile,
      date: date ?? this.date,
      type: type ?? this.type,
      source: source ?? this.source,
      right: right ?? this.right,
      left: left ?? this.left,
      ipdDistance: ipdDistance != null ? ipdDistance() : this.ipdDistance,
      ipdNear: ipdNear != null ? ipdNear() : this.ipdNear,
      checkedBy: checkedBy ?? this.checkedBy,
      doctorName: doctorName ?? this.doctorName,
      remarks: remarks ?? this.remarks,
      notes: notes ?? this.notes,
      photoPaths: photoPaths ?? this.photoPaths,
    );
  }

  Map<String, dynamic> toMap() => {
        'rxNo': rxNo,
        'customerId': customerId,
        'customerName': customerName,
        'customerMobile': customerMobile,
        'date': date.toIso8601String(),
        'type': type.name,
        'source': source.name,
        'right': right.toMap(),
        'left': left.toMap(),
        'ipdDistance': ipdDistance,
        'ipdNear': ipdNear,
        'checkedBy': checkedBy,
        'doctorName': doctorName,
        'remarks': remarks,
        'notes': notes,
        'photoPaths': photoPaths,
        'keywords': keywords,
      };

  factory Prescription.fromMap(String id, Map<String, dynamic> m) => Prescription(
        id: id,
        rxNo: m['rxNo'] as String? ?? '',
        customerId: m['customerId'] as String,
        customerName: m['customerName'] as String? ?? '',
        customerMobile: m['customerMobile'] as String? ?? '',
        date: DateTime.parse(m['date'] as String),
        type: RxType.values.byName(m['type'] as String? ?? 'spectacle'),
        source: RxSource.values.byName(m['source'] as String? ?? 'inShop'),
        right: EyePower.fromMap(m['right'] as Map<String, dynamic>?),
        left: EyePower.fromMap(m['left'] as Map<String, dynamic>?),
        ipdDistance: (m['ipdDistance'] as num?)?.toDouble(),
        ipdNear: (m['ipdNear'] as num?)?.toDouble(),
        checkedBy: m['checkedBy'] as String? ?? '',
        doctorName: m['doctorName'] as String? ?? '',
        remarks: m['remarks'] as String? ?? '',
        notes: m['notes'] as String? ?? '',
        photoPaths: List<String>.from(m['photoPaths'] as List? ?? const []),
      );
}
