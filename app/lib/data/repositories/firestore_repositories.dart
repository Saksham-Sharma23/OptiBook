import 'dart:async';
import 'dart:developer' as dev;
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/bill.dart';
import '../models/customer.dart';
import '../models/prescription.dart';
import '../models/shop.dart';
import '../models/trash.dart';
import '../search.dart';
import '../session.dart';
import 'repositories.dart';

// ---------------------------------------------------------------------------
// Cloud Firestore implementation of the repository interfaces.
//
// Layout:  shops/{shopId}/{customers|prescriptions|bills|counters|trash}/{id}
//          shops/{shopId}  (document fields = ShopSettings)
//
// Writes are NOT awaited: Firestore applies them to the on-device cache at once
// and syncs when online, so saving never hangs offline. Errors (e.g. rules
// rejections) are logged.
// ---------------------------------------------------------------------------

/// Schema version written on every document, for migrations.
/// 1: first release. 2: search `keywords` (older records are upgraded by `upgradeOldRecords`).
const kSchemaVersion = 2;

/// Model fields stored as Firestore Timestamps (models keep ISO strings).
const _dateKeys = {'createdAt', 'date', 'deliveryDate'};

/// Records moved to or from the Trash per batch. Each one costs the security rules
/// up to three document reads, and a batch may make at most 20.
const kTrashBatch = 5;

/// Export and delete-shop reads must come from the server, not a partial cache.
const _serverTimeout = Duration(seconds: 30);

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
  CollectionReference<Map<String, dynamic>> get trash => col('trash');

  /// The audit stamps every write needs (the rules check both).
  Map<String, Object> get audit => {'updatedAt': FieldValue.serverTimestamp(), 'updatedBy': session.uid};

  /// Adds audit fields to a document body.
  Map<String, dynamic> stamped(Map<String, dynamic> body, {required bool create}) => {
        ...(toFirestore(body) as Map).cast<String, dynamic>(),
        ...audit,
        if (create) 'createdBy': session.uid,
        'schema': kSchemaVersion,
      };

  Future<ShopSettings> settings() async {
    final d = await shop.get();
    return d.exists ? ShopSettings.fromMap(_read(d)) : const ShopSettings();
  }

  /// Next gap-free number from `counters/{type}` (e.g. INV-0042).
  /// Transactions need the server; offline we return a temporary `PREFIX-T-XXXX`
  /// number that [finalizePending] replaces once the device is back online.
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
          final data = current.data();
          if (data?['numberPending'] != true) return false;
          final c = await tx.get(counterRef);
          final next = ((c.data()?['value'] as num?)?.toInt() ?? 0) + 1;
          final number = '$prefix-${next.toString().padLeft(4, '0')}';
          tx.set(counterRef, {'value': next});
          tx.update(d.reference, {
            field: number,
            'numberPending': false,
            'keywords': billKeywords(
                data!['customerName'] as String? ?? '', data['customerMobile'] as String? ?? '', number),
            ...audit,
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

  /// Commits [ops] in batches of [size] (Firestore allows 500 writes per batch).
  void batched(List<void Function(WriteBatch)> ops, String what, {int size = 450}) {
    for (var i = 0; i < ops.length; i += size) {
      final batch = db.batch();
      for (final op in ops.skip(i).take(size)) {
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

  /// Every document of [q] from the server (export). Throws when offline.
  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> allFromServer(Query<Map<String, dynamic>> q) async {
    final snap = await q.get(const GetOptions(source: Source.server)).timeout(_serverTimeout);
    return snap.docs;
  }

  /// Moves [docs] to the Trash as one group. Each record is copied to `trash/{id}`
  /// and removed in the same batch (the rules check the copy is faithful).
  /// Pass the lead record last, so it is the last to go.
  void moveToTrash(List<DocumentSnapshot<Map<String, dynamic>>> docs, {required String groupId}) {
    _batchedPairs([
      for (final d in docs.where((d) => d.exists))
        (b) {
          final collection = d.reference.parent.id;
          final label = trashLabel(collection, d.id, _read(d));
          b.set(trash.doc(d.id), {
            'collection': collection,
            'data': d.data(),
            'groupId': groupId,
            'title': label.title,
            'subtitle': label.subtitle,
            'deletedAt': FieldValue.serverTimestamp(),
            'deletedBy': session.uid,
          });
          b.delete(d.reference);
        },
    ], 'trash $groupId');
  }

  void _batchedPairs(List<void Function(WriteBatch)> ops, String what) => batched(ops, what, size: kTrashBatch);

  /// Puts trashed records back. Customers go first, so a restored bill never
  /// points at a customer that isn't there yet.
  void restoreFromTrash(List<DocumentSnapshot<Map<String, dynamic>>> entries) {
    final ordered = [...entries]..sort((a, b) => (a.data()?['collection'] == 'customers' ? 0 : 1)
        .compareTo(b.data()?['collection'] == 'customers' ? 0 : 1));
    _batchedPairs([
      for (final e in ordered)
        if (kTrashCollections.contains(e.data()?['collection']))
          (b) {
            final collection = e.data()!['collection'] as String;
            final raw = (e.data()!['data'] as Map).cast<String, dynamic>();
            final model = (fromFirestore(raw) as Map).cast<String, dynamic>();
            b.set(col(collection).doc(e.id), {
              ...raw,
              'keywords': keywordsOf(collection, e.id, model),
              'schema': kSchemaVersion,
              ...audit,
            });
            b.delete(e.reference);
          },
    ], 'restore');
  }

  /// Adds keywords to up to [kUpgradeBatch] documents saved before schema 2.
  Future<int> upgrade(String collection) async {
    final q = await col(collection).where('schema', isLessThan: kSchemaVersion).limit(kUpgradeBatch).get();
    if (q.docs.isEmpty) return 0;
    batched([
      for (final d in q.docs)
        (b) => b.update(d.reference, {
              'keywords': keywordsOf(collection, d.id, _read(d)),
              'schema': kSchemaVersion,
              ...audit,
            }),
    ], 'upgrade $collection');
    return q.docs.length;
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

/// Firestore query for [query]'s search token, or null for an empty query.
Query<Map<String, dynamic>>? _keywordQuery(CollectionReference<Map<String, dynamic>> col, String query) {
  final token = searchToken(query);
  return token == null ? null : col.where('keywords', arrayContains: token);
}

// ---------------------------------------------------------------------------

class FirestoreCustomerRepository implements CustomerRepository {
  FirestoreCustomerRepository(FirebaseFirestore db, ShopSession session) : _s = _ShopStore(db, session);
  final _ShopStore _s;

  CollectionReference<Map<String, dynamic>> get _col => _s.col('customers');
  Customer _model(DocumentSnapshot<Map<String, dynamic>> d) => Customer.fromMap(d.id, _read(d));
  List<Customer> _list(QuerySnapshot<Map<String, dynamic>> q) => q.docs.map(_model).toList();

  @override
  Stream<List<Customer>> watchPage({int limit = kPageSize}) =>
      _col.orderBy('nameLower').limit(limit).snapshots().map(_list);

  @override
  Stream<List<Customer>> search(String query, {int limit = kSearchLimit}) {
    final q = _keywordQuery(_col, query);
    if (q == null) return watchPage(limit: limit);
    return q
        .orderBy('nameLower')
        .limit(limit)
        .snapshots()
        .map((s) => _list(s).where((c) => c.matches(query)).toList());
  }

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

    // Keep the copied name/mobile (and the search keywords built from them) on
    // their prescriptions and bills in step.
    if (previous != null && (previous.name != saved.name || previous.mobile != saved.mobile)) {
      final rx = await _s.col('prescriptions').where('customerId', isEqualTo: saved.id).get();
      final bills = await _s.col('bills').where('customerId', isEqualTo: saved.id).get();
      Map<String, Object> patch(String number) => {
            'customerName': saved.name,
            'customerMobile': saved.mobile,
            'keywords': billKeywords(saved.name, saved.mobile, number),
            ..._s.audit,
          };
      _s.batched([
        for (final d in rx.docs) (b) => b.update(d.reference, patch(d.data()['rxNo'] as String? ?? '')),
        for (final d in bills.docs) (b) => b.update(d.reference, patch(d.data()['billNo'] as String? ?? '')),
      ], 'rename ${saved.id}');
    }
    return saved;
  }

  @override
  Future<void> delete(String id) async {
    final me = await _col.doc(id).get();
    if (!me.exists) return;
    final rx = await _s.col('prescriptions').where('customerId', isEqualTo: id).get();
    final bills = await _s.col('bills').where('customerId', isEqualTo: id).get();
    _s.moveToTrash([...rx.docs, ...bills.docs, me], groupId: id);
  }

  @override
  Future<int?> count() => _s.count(_col);

  @override
  Future<List<Customer>> all() async => (await _s.allFromServer(_col.orderBy('nameLower'))).map(_model).toList();

  @override
  Future<int> upgradeOldRecords() => _s.upgrade('customers');
}

class FirestorePrescriptionRepository implements PrescriptionRepository {
  FirestorePrescriptionRepository(FirebaseFirestore db, ShopSession session) : _s = _ShopStore(db, session);
  final _ShopStore _s;

  CollectionReference<Map<String, dynamic>> get _col => _s.col('prescriptions');
  Prescription _model(DocumentSnapshot<Map<String, dynamic>> d) => Prescription.fromMap(d.id, _read(d));
  List<Prescription> _list(QuerySnapshot<Map<String, dynamic>> q) => q.docs.map(_model).toList();

  @override
  Stream<List<Prescription>> watchRecent({int limit = kPageSize, DateTime? from, DateTime? to}) {
    Query<Map<String, dynamic>> q = _col;
    if (from != null) {
      q = q.where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(DateTime(from.year, from.month, from.day)));
    }
    if (to != null) {
      q = q.where('date', isLessThan: Timestamp.fromDate(DateTime(to.year, to.month, to.day + 1)));
    }
    return q.orderBy('date', descending: true).limit(limit).snapshots().map(_list);
  }

  @override
  Stream<List<Prescription>> search(String query, {int limit = kSearchLimit}) {
    final q = _keywordQuery(_col, query);
    if (q == null) return watchRecent(limit: limit);
    return q
        .orderBy('date', descending: true)
        .limit(limit)
        .snapshots()
        .map((s) => _list(s).where((r) => r.matches(query)).toList());
  }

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
  Future<void> delete(String id) async => _s.moveToTrash([await _col.doc(id).get()], groupId: id);

  @override
  Future<int?> count() => _s.count(_col);

  @override
  Future<List<Prescription>> all() async =>
      (await _s.allFromServer(_col.orderBy('date', descending: true))).map(_model).toList();

  @override
  Future<int> upgradeOldRecords() => _s.upgrade('prescriptions');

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
  Stream<List<Bill>> watchRecent({int limit = kPageSize, OrderStatus? status}) {
    Query<Map<String, dynamic>> q = _col;
    if (status != null) q = q.where('status', isEqualTo: status.name);
    return q.orderBy('date', descending: true).limit(limit).snapshots().map(_list);
  }

  @override
  Stream<List<Bill>> search(String query, {int limit = kSearchLimit}) {
    final q = _keywordQuery(_col, query);
    if (q == null) return watchRecent(limit: limit);
    return q
        .orderBy('date', descending: true)
        .limit(limit)
        .snapshots()
        .map((s) => _list(s).where((b) => b.matches(query)).toList());
  }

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
  Future<void> delete(String id) async => _s.moveToTrash([await _col.doc(id).get()], groupId: id);

  @override
  Future<int?> count() => _s.count(_col);

  @override
  Future<List<Bill>> all() async => (await _s.allFromServer(_col.orderBy('date', descending: true))).map(_model).toList();

  @override
  Future<int> upgradeOldRecords() => _s.upgrade('bills');

  @override
  Future<int> finalizePendingNumbers() => _s.finalizePending(collection: 'bills', counter: 'bill', field: 'billNo');
}

class FirestoreTrashRepository implements TrashRepository {
  FirestoreTrashRepository(FirebaseFirestore db, ShopSession session) : _s = _ShopStore(db, session);
  final _ShopStore _s;

  TrashEntry _entry(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return TrashEntry(
      id: d.id,
      collection: m['collection'] as String? ?? '',
      groupId: m['groupId'] as String? ?? d.id,
      title: m['title'] as String? ?? '',
      subtitle: m['subtitle'] as String? ?? '',
      // Null for a moment after deleting, until the server's time arrives.
      deletedAt: (m['deletedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      data: ((fromFirestore(m['data']) as Map?) ?? const {}).cast<String, dynamic>(),
    );
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _group(String groupId) async =>
      (await _s.trash.where('groupId', isEqualTo: groupId).get()).docs;

  @override
  Stream<List<TrashEntry>> watch() => _s.trash
      .orderBy('deletedAt', descending: true)
      .limit(500)
      .snapshots()
      .map((q) => q.docs.map(_entry).toList());

  @override
  Future<void> restore(String groupId) async {
    final entries = <String, DocumentSnapshot<Map<String, dynamic>>>{
      for (final d in await _group(groupId)) d.id: d,
    };
    // A bill or prescription needs its customer: bring the customer back too if
    // they are in the Trash, with whatever was deleted along with them.
    final customerIds = {
      for (final d in entries.values)
        if (d.data()?['collection'] != 'customers') (d.data()?['data'] as Map?)?['customerId'] as String?,
    }.whereType<String>().where((id) => !entries.containsKey(id));
    for (final id in customerIds) {
      final c = await _s.trash.doc(id).get();
      if (!c.exists) continue;
      for (final d in await _group(c.data()!['groupId'] as String? ?? id)) {
        entries[d.id] = d;
      }
      entries[c.id] = c;
    }
    _s.restoreFromTrash(entries.values.toList());
  }

  @override
  Future<void> purge(String groupId) async {
    final docs = await _group(groupId);
    _s.batched([for (final d in docs) (b) => b.delete(d.reference)], 'purge $groupId');
  }

  @override
  Future<void> empty() async {
    final docs = (await _s.trash.get()).docs;
    _s.batched([for (final d in docs) (b) => b.delete(d.reference)], 'empty trash');
  }

  @override
  Future<int> purgeExpired({DateTime? now}) async {
    final cutoff = (now ?? DateTime.now()).subtract(kTrashKeep);
    final docs = (await _s.trash.where('deletedAt', isLessThan: Timestamp.fromDate(cutoff)).limit(400).get()).docs;
    _s.batched([for (final d in docs) (b) => b.delete(d.reference)], 'purge expired');
    return docs.length;
  }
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
          ..._s.audit,
        }, SetOptions(merge: true)),
        'settings',
      );
}
