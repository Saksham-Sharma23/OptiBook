import 'dart:async';
import 'dart:developer' as dev;
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/bill.dart';
import '../models/customer.dart';
import '../models/prescription.dart';
import '../models/shop.dart';
import '../session.dart';
import 'repositories.dart';

// ---------------------------------------------------------------------------
// Cloud Firestore implementation of the repository interfaces.
//
// Layout:  shops/{shopId}/{customers|prescriptions|bills|counters}/{id}
//          shops/{shopId}  (document fields = ShopSettings)
//
// Writes are NOT awaited: Firestore applies them to the on-device cache at once
// and syncs when online, so saving never hangs offline. Errors (e.g. rules
// rejections) are logged.
// ---------------------------------------------------------------------------

/// Schema version written on every document, for future migrations.
const kSchemaVersion = 1;

/// Model fields stored as Firestore Timestamps (models keep ISO strings).
const _dateKeys = {'createdAt', 'date', 'deliveryDate'};

Object? toFirestore(Object? value, [String? key]) {
  if (value is Map) return value.map((k, v) => MapEntry(k, toFirestore(v, k as String)));
  if (value is List) return value.map((e) => toFirestore(e)).toList();
  if (value is String && key != null && _dateKeys.contains(key)) return Timestamp.fromDate(DateTime.parse(value));
  return value;
}

Object? fromFirestore(Object? value) {
  if (value is Timestamp) return value.toDate().toIso8601String();
  if (value is Map) return value.map((k, v) => MapEntry(k as String, fromFirestore(v)));
  if (value is List) return value.map(fromFirestore).toList();
  return value;
}

Map<String, dynamic> _read(DocumentSnapshot<Map<String, dynamic>> d) =>
    (fromFirestore(d.data()) as Map).cast<String, dynamic>();

void _fireAndForget(Future<void> write, String what) {
  write.catchError((Object e) => dev.log('Firestore write failed: $what', error: e, name: 'optibook'));
}

/// Shared helpers for one shop's data.
class _ShopStore {
  _ShopStore(this.db, this.session);
  final FirebaseFirestore db;
  final ShopSession session;

  DocumentReference<Map<String, dynamic>> get shop => db.collection('shops').doc(session.shopId);
  CollectionReference<Map<String, dynamic>> col(String name) => shop.collection(name);

  /// Adds audit fields to a document body.
  Map<String, dynamic> stamped(Map<String, dynamic> body, {required bool create}) => {
        ...(toFirestore(body) as Map).cast<String, dynamic>(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': session.uid,
        if (create) 'createdBy': session.uid,
        'schema': kSchemaVersion,
      };

  Future<ShopSettings> settings() async {
    final d = await shop.get();
    return d.exists ? ShopSettings.fromMap(_read(d)) : const ShopSettings();
  }

  /// Next gap-free number from `counters/{type}` (e.g. INV-0042).
  /// Transactions need the server; offline we return a temporary `PREFIX-T-XXXX`
  /// number that phase B3 replaces once the device is back online.
  Future<({String number, bool pending})> nextNumber(String type, String prefix) async {
    final ref = col('counters').doc(type);
    try {
      final n = await db.runTransaction<int>((tx) async {
        final snap = await tx.get(ref);
        final next = ((snap.data()?['value'] as num?)?.toInt() ?? 0) + 1;
        tx.set(ref, {'value': next});
        return next;
      }).timeout(const Duration(seconds: 6));
      return (number: '$prefix-${n.toString().padLeft(4, '0')}', pending: false);
    } catch (e) {
      dev.log('Counter $type unavailable, using a temporary number', error: e, name: 'optibook');
      const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
      final r = Random();
      final tmp = List.generate(4, (_) => chars[r.nextInt(chars.length)]).join();
      return (number: '$prefix-T-$tmp', pending: true);
    }
  }

  /// Gives every record still marked `numberPending` its permanent number.
  /// Each one runs in its own transaction that re-checks it is still pending,
  /// so two phones fixing the same record can't double-number it.
  Future<int> finalizePending({required String collection, required String counter, required String field}) async {
    final q = col(collection).where('numberPending', isEqualTo: true);
    QuerySnapshot<Map<String, dynamic>> snap;
    try {
      // Pending records are created on this device, so the local cache knows
      // about them; checking it first costs no server reads.
      snap = await q.get(const GetOptions(source: Source.cache));
    } catch (_) {
      snap = await q.get();
    }
    if (snap.docs.isEmpty) return 0;

    final s = await settings();
    final prefix = counter == 'bill' ? s.billPrefix : s.rxPrefix;
    final counterRef = col('counters').doc(counter);
    var fixed = 0;
    for (final d in snap.docs) {
      try {
        final ok = await db.runTransaction<bool>((tx) async {
          final current = await tx.get(d.reference);
          if (current.data()?['numberPending'] != true) return false;
          final c = await tx.get(counterRef);
          final next = ((c.data()?['value'] as num?)?.toInt() ?? 0) + 1;
          tx.set(counterRef, {'value': next});
          tx.update(d.reference, {
            field: '$prefix-${next.toString().padLeft(4, '0')}',
            'numberPending': false,
            'updatedAt': FieldValue.serverTimestamp(),
            'updatedBy': session.uid,
          });
          return true;
        }).timeout(const Duration(seconds: 6));
        if (ok) fixed++;
      } catch (e) {
        dev.log('Still offline; temporary numbers kept for now', error: e, name: 'optibook');
        break;
      }
    }
    return fixed;
  }

  /// Commits [refs] operations in batches under Firestore's 500-write limit.
  void batched(List<void Function(WriteBatch)> ops, String what) {
    for (var i = 0; i < ops.length; i += 450) {
      final batch = db.batch();
      for (final op in ops.skip(i).take(450)) {
        op(batch);
      }
      _fireAndForget(batch.commit(), what);
    }
  }

  Future<int?> count(Query<Map<String, dynamic>> q) async {
    try {
      final r = await q.count().get().timeout(const Duration(seconds: 6));
      return r.count;
    } catch (_) {
      return null;
    }
  }
}

/// Emits the union of two list streams (deduplicated by [idOf]), sorted with [sort].
Stream<List<T>> _union<T>(Stream<List<T>> a, Stream<List<T>> b, String Function(T) idOf, int Function(T, T) sort) {
  late final StreamController<List<T>> out;
  StreamSubscription<List<T>>? sa;
  StreamSubscription<List<T>>? sb;
  List<T>? la;
  List<T>? lb;
  void emit() {
    if (la == null || lb == null) return;
    final m = <String, T>{for (final x in la!) idOf(x): x, for (final x in lb!) idOf(x): x};
    out.add(m.values.toList()..sort(sort));
  }

  out = StreamController<List<T>>(
    onListen: () {
      sa = a.listen((v) {
        la = v;
        emit();
      }, onError: out.addError);
      sb = b.listen((v) {
        lb = v;
        emit();
      }, onError: out.addError);
    },
    onCancel: () async {
      await sa?.cancel();
      await sb?.cancel();
    },
  );
  return out.stream;
}

// ---------------------------------------------------------------------------

class FirestoreCustomerRepository implements CustomerRepository {
  FirestoreCustomerRepository(FirebaseFirestore db, ShopSession session) : _s = _ShopStore(db, session);
  final _ShopStore _s;

  CollectionReference<Map<String, dynamic>> get _col => _s.col('customers');
  Customer _model(DocumentSnapshot<Map<String, dynamic>> d) => Customer.fromMap(d.id, _read(d));

  @override
  Stream<List<Customer>> watchAll() =>
      _col.orderBy('nameLower').snapshots().map((q) => q.docs.map(_model).toList());

  @override
  Stream<Customer?> watch(String id) => _col.doc(id).snapshots().map((d) => d.exists ? _model(d) : null);

  @override
  Future<Customer?> get(String id) async {
    final d = await _col.doc(id).get();
    return d.exists ? _model(d) : null;
  }

  @override
  Future<Customer?> findByMobile(String mobile) async {
    final q = await _col.where('mobile', isEqualTo: mobile).limit(1).get();
    return q.docs.isEmpty ? null : _model(q.docs.first);
  }

  @override
  Future<Customer> save(Customer customer) async {
    final create = customer.id.isEmpty;
    final previous = create ? null : await get(customer.id);
    final saved = create
        ? Customer.fromMap(_col.doc().id, customer.toMap()..['createdAt'] = DateTime.now().toIso8601String())
        : customer;
    _fireAndForget(
      _col.doc(saved.id).set(_s.stamped(saved.toMap(), create: create), SetOptions(merge: true)),
      'customer ${saved.id}',
    );

    // Keep the copied name/mobile on their prescriptions and bills in step.
    if (previous != null && (previous.name != saved.name || previous.mobile != saved.mobile)) {
      final patch = {'customerName': saved.name, 'customerMobile': saved.mobile, 'updatedBy': _s.session.uid};
      final rx = await _s.col('prescriptions').where('customerId', isEqualTo: saved.id).get();
      final bills = await _s.col('bills').where('customerId', isEqualTo: saved.id).get();
      _s.batched([
        for (final d in [...rx.docs, ...bills.docs]) (b) => b.update(d.reference, patch),
      ], 'rename ${saved.id}');
    }
    return saved;
  }

  @override
  Future<void> delete(String id) async {
    final rx = await _s.col('prescriptions').where('customerId', isEqualTo: id).get();
    final bills = await _s.col('bills').where('customerId', isEqualTo: id).get();
    _s.batched([
      for (final d in [...rx.docs, ...bills.docs]) (b) => b.delete(d.reference),
      (b) => b.delete(_col.doc(id)),
    ], 'delete customer $id');
  }
}

class FirestorePrescriptionRepository implements PrescriptionRepository {
  FirestorePrescriptionRepository(FirebaseFirestore db, ShopSession session) : _s = _ShopStore(db, session);
  final _ShopStore _s;

  CollectionReference<Map<String, dynamic>> get _col => _s.col('prescriptions');
  Prescription _model(DocumentSnapshot<Map<String, dynamic>> d) => Prescription.fromMap(d.id, _read(d));
  List<Prescription> _list(QuerySnapshot<Map<String, dynamic>> q) => q.docs.map(_model).toList();

  @override
  Stream<List<Prescription>> watchRecent({int limit = kRecentLimit}) =>
      _col.orderBy('date', descending: true).limit(limit).snapshots().map(_list);

  @override
  Stream<List<Prescription>> watchForCustomer(String customerId) => _col
      .where('customerId', isEqualTo: customerId)
      .orderBy('date', descending: true)
      .snapshots()
      .map(_list);

  @override
  Stream<Prescription?> watch(String id) => _col.doc(id).snapshots().map((d) => d.exists ? _model(d) : null);

  @override
  Future<Prescription?> get(String id) async {
    final d = await _col.doc(id).get();
    return d.exists ? _model(d) : null;
  }

  @override
  Future<Prescription> save(Prescription rx) async {
    final create = rx.id.isEmpty;
    var saved = rx;
    var pending = false;
    if (create) {
      final settings = await _s.settings();
      final n = await _s.nextNumber('rx', settings.rxPrefix);
      pending = n.pending;
      saved = Prescription.fromMap(_col.doc().id, rx.toMap()..['rxNo'] = n.number);
    }
    _fireAndForget(
      _col.doc(saved.id).set({
        ..._s.stamped(saved.toMap(), create: create),
        if (create) 'numberPending': pending,
      }, SetOptions(merge: true)),
      'prescription ${saved.id}',
    );
    return saved;
  }

  @override
  Future<void> delete(String id) async => _fireAndForget(_col.doc(id).delete(), 'delete prescription $id');

  @override
  Future<int?> count() => _s.count(_col);

  @override
  Future<int> finalizePendingNumbers() =>
      _s.finalizePending(collection: 'prescriptions', counter: 'rx', field: 'rxNo');
}

class FirestoreBillRepository implements BillRepository {
  FirestoreBillRepository(FirebaseFirestore db, ShopSession session) : _s = _ShopStore(db, session);
  final _ShopStore _s;

  CollectionReference<Map<String, dynamic>> get _col => _s.col('bills');
  Bill _model(DocumentSnapshot<Map<String, dynamic>> d) => Bill.fromMap(d.id, _read(d));
  List<Bill> _list(QuerySnapshot<Map<String, dynamic>> q) => q.docs.map(_model).toList();
  static int _newestFirst(Bill a, Bill b) => b.date.compareTo(a.date);

  @override
  Stream<List<Bill>> watchRecent({int limit = kRecentLimit}) =>
      _col.orderBy('date', descending: true).limit(limit).snapshots().map(_list);

  @override
  Stream<List<Bill>> watchDue() =>
      _col.where('hasDue', isEqualTo: true).orderBy('date', descending: true).snapshots().map(_list);

  @override
  Stream<List<Bill>> watchOpenOrders() => _col
      .where('status', whereIn: [OrderStatus.ordered.name, OrderStatus.inLab.name, OrderStatus.ready.name])
      .orderBy('date', descending: true)
      .snapshots()
      .map(_list);

  @override
  Stream<List<Bill>> watchActivityOn(DateTime day) {
    final k = dayKey(day);
    return _union<Bill>(
      _col.where('dateDay', isEqualTo: k).snapshots().map(_list),
      _col.where('paymentDays', arrayContains: k).snapshots().map(_list),
      (b) => b.id,
      _newestFirst,
    );
  }

  @override
  Stream<List<Bill>> watchForCustomer(String customerId) => _col
      .where('customerId', isEqualTo: customerId)
      .orderBy('date', descending: true)
      .snapshots()
      .map(_list);

  @override
  Stream<Bill?> watch(String id) => _col.doc(id).snapshots().map((d) => d.exists ? _model(d) : null);

  @override
  Future<Bill?> get(String id) async {
    final d = await _col.doc(id).get();
    return d.exists ? _model(d) : null;
  }

  @override
  Future<Bill> save(Bill bill) async {
    final create = bill.id.isEmpty;
    var saved = bill;
    var pending = false;
    if (create) {
      final settings = await _s.settings();
      final n = await _s.nextNumber('bill', settings.billPrefix);
      pending = n.pending;
      saved = Bill.fromMap(_col.doc().id, bill.toMap()..['billNo'] = n.number);
    }
    _fireAndForget(
      _col.doc(saved.id).set({
        ..._s.stamped(saved.toMap(), create: create),
        if (create) 'numberPending': pending,
      }, SetOptions(merge: true)),
      'bill ${saved.id}',
    );
    return saved;
  }

  @override
  Future<void> delete(String id) async => _fireAndForget(_col.doc(id).delete(), 'delete bill $id');

  @override
  Future<int?> count() => _s.count(_col);

  @override
  Future<int> finalizePendingNumbers() => _s.finalizePending(collection: 'bills', counter: 'bill', field: 'billNo');
}

class FirestoreSettingsRepository implements SettingsRepository {
  FirestoreSettingsRepository(FirebaseFirestore db, ShopSession session) : _s = _ShopStore(db, session);
  final _ShopStore _s;

  @override
  Stream<ShopSettings> watch() =>
      _s.shop.snapshots().map((d) => d.exists ? ShopSettings.fromMap(_read(d)) : const ShopSettings());

  @override
  Future<ShopSettings> get() => _s.settings();

  @override
  Future<void> save(ShopSettings settings) async => _fireAndForget(
        _s.shop.set({
          ...settings.toMap(),
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': _s.session.uid,
        }, SetOptions(merge: true)),
        'settings',
      );
}
