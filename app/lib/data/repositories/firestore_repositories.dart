import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
// The aggregate fields, by prefix: `count` is also a method of the repositories.
import 'package:cloud_firestore/cloud_firestore.dart' as fs show count, sum;

import '../../core/telemetry.dart';
import '../models/bill.dart';
import '../models/customer.dart';
import '../models/parse.dart';
import '../models/prescription.dart';
import '../models/shop.dart';
import '../models/trash.dart';
import '../search.dart';
import '../session.dart';
import '../sync_status.dart';
import 'live_query.dart';
import 'repositories.dart';

// ---------------------------------------------------------------------------
// Cloud Firestore implementation of the repository interfaces.
//
// Layout:  shops/{shopId}/{customers|prescriptions|bills|counters|trash}/{id}
//          shops/{shopId}  (document fields = ShopSettings)
//
// Writes are NOT awaited: Firestore applies them to the on-device cache at once
// and syncs when online, so saving never hangs offline. Each one is reported to
// WriteTracker, which shows "N waiting" until the server confirms it and tells
// the user if the server refuses it (see sync_status.dart).
// ---------------------------------------------------------------------------

/// Schema version written on every document, for migrations (older records are upgraded
/// by `upgradeOldRecords`). 1: first release. 2: search `keywords`.
/// 3: bill payments stored as a map keyed by payment id (was a list).
/// 4: name pairs in `keywords` (two-word search); customers' `birthday` ("MM-dd").
const kSchemaVersion = 4;

/// Model fields stored as Firestore Timestamps (models keep ISO strings).
const _dateKeys = {'createdAt', 'date', 'deliveryDate'};

/// Records moved to or from the Trash per batch. Each one costs the security rules
/// up to three document reads, and a batch may make at most 20.
const kTrashBatch = 5;

/// Export and delete-shop reads must come from the server, not a partial cache.
const _serverTimeout = Duration(seconds: 30);

Object? toFirestore(Object? value, [String? key]) {
  if (value is Map) return value.map<String, Object?>((k, v) => MapEntry('$k', toFirestore(v, '$k')));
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

/// [what] names the change for the user, starting a sentence: "Bill INV-0042".
/// Its first word ("Bill", "Customer") is all that goes into the crash report:
/// the rest can be a customer's name.
void _fireAndForget(Future<void> write, String what, {bool bills = false}) {
  WriteTracker.instance.track(write, what);
  write.catchError((Object e, StackTrace st) {
    Telemetry.error(e, st, reason: 'Write refused: ${what.split(' ').first}');
  });
  if (bills) {
    // Home's totals are counted by the server, which knows of a change only once it
    // arrives: tell them to count again then (or after a few seconds offline, when
    // they are worked out from the phone's copy instead).
    write
        .timeout(const Duration(seconds: 5))
        .then((_) {}, onError: (Object _) {})
        .whenComplete(() => _billWrites.add(null));
  }
}

/// See [BillRepository.changes].
final _billWrites = StreamController<void>.broadcast();

/// Ids of unreadable records already reported this session, so a list that keeps
/// updating doesn't report the same one again and again.
final _reportedBad = <String>{};

/// Every readable record of [docs]. An unreadable one is skipped (and reported once)
/// instead of stopping the whole list from loading.
List<T> _readAll<T>(
  Iterable<DocumentSnapshot<Map<String, dynamic>>> docs,
  T Function(DocumentSnapshot<Map<String, dynamic>>) read,
) => readEach(
  docs,
  read,
  onBad: (d, e) {
    if (_reportedBad.add(d.reference.path)) {
      Telemetry.error(e, null, reason: 'Unreadable ${d.reference.parent.id} record ${d.id}');
    }
  },
);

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

  /// The shop's settings. The phone's copy first: every screen shares one listener on
  /// the shop document, so it is current, and reading it costs no wait and no read.
  /// The server only when the phone has no copy yet.
  Future<ShopSettings> settings() async {
    try {
      final cached = await shop.get(const GetOptions(source: Source.cache));
      if (cached.exists) return ShopSettings.fromMap(_read(cached));
    } catch (_) {
      // Not on this phone yet.
    }
    final d = await shop.get();
    return d.exists ? ShopSettings.fromMap(_read(d)) : const ShopSettings();
  }

  /// The phone's copy of [ref], or null if it has none (no waiting on the network).
  Future<DocumentSnapshot<Map<String, dynamic>>?> cachedOrNull(DocumentReference<Map<String, dynamic>> ref) async {
    try {
      final d = await ref.get(const GetOptions(source: Source.cache));
      return d.exists ? d : null;
    } catch (_) {
      return null;
    }
  }

  /// [ref] from the phone's copy when it has one, else from the server.
  Future<DocumentSnapshot<Map<String, dynamic>>> cacheFirst(DocumentReference<Map<String, dynamic>> ref) async =>
      await cachedOrNull(ref) ?? await ref.get();

  /// The number the next record will most likely get, without taking it. Reads the
  /// counter (from the server, or the phone's copy when offline).
  Future<String?> peekNumber(String type, String prefix) async {
    try {
      final snap = await col('counters').doc(type).get().timeout(const Duration(seconds: 4));
      final next = ((snap.data()?['value'] as num?)?.toInt() ?? 0) + 1;
      return '$prefix-${next.toString().padLeft(4, '0')}';
    } catch (_) {
      return null;
    }
  }

  /// A temporary `PREFIX-T-XXXX` number for a new record. Saving never waits for
  /// the server: the record is stored at once under this number, and [numberOnceSaved]
  /// gives it its permanent one as soon as the server has it.
  String temporaryNumber(String prefix) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random();
    return '$prefix-T-${List.generate(4, (_) => chars[r.nextInt(chars.length)]).join()}';
  }

  /// Permanent numbers are handed out one at a time across the app, so records saved
  /// in a row are numbered in that order.
  static Future<void> _numbering = Future<void>.value();

  /// Once [write] (the new record at [ref]) reaches the server, gives the record its
  /// permanent number. Offline, the write completes when the phone reconnects; if the
  /// app closes first, background sync ([finalizePending]) finishes the job.
  ///
  /// The counter goes up only in the transaction that also stamps the number on the
  /// record, so a slow network can't use up a number without a record to carry it.
  void numberOnceSaved(
    Future<void> write,
    DocumentReference<Map<String, dynamic>> ref, {
    required String counter,
    required String field,
    required String prefix,
  }) {
    final next = _numbering.then((_) async {
      try {
        await write;
        await _finalizeOne(ref, counter: counter, field: field, prefix: prefix);
      } catch (e) {
        Telemetry.log('Permanent number not given yet ($e); background sync will retry');
      }
    });
    _numbering = next;
  }

  /// Gives the record at [ref] its permanent number if it is still waiting for one.
  /// Runs in a transaction that re-checks it is still pending, so two phones fixing
  /// the same record can't double-number it. True if it was numbered.
  Future<bool> _finalizeOne(
    DocumentReference<Map<String, dynamic>> ref, {
    required String counter,
    required String field,
    required String prefix,
  }) {
    final counterRef = col('counters').doc(counter);
    return db.runTransaction<bool>((tx) async {
      final current = await tx.get(ref);
      final data = current.data();
      if (data?['numberPending'] != true) return false;
      final c = await tx.get(counterRef);
      final next = ((c.data()?['value'] as num?)?.toInt() ?? 0) + 1;
      final number = '$prefix-${next.toString().padLeft(4, '0')}';
      tx.set(counterRef, {'value': next});
      tx.update(ref, {
        field: number,
        'numberPending': false,
        'keywords': billKeywords(
          data!['customerName'] as String? ?? '',
          data['customerMobile'] as String? ?? '',
          number,
        ),
        ...audit,
      });
      return true;
    });
  }

  /// Gives every record still marked `numberPending` its permanent number
  /// (records saved offline, or while the app was closed before it could).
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
    var fixed = 0;
    for (final d in snap.docs) {
      try {
        // A transaction that outlives the timeout still numbers its record (the
        // counter and the number are written together), so no number is lost.
        final ok = await _finalizeOne(
          d.reference,
          counter: counter,
          field: field,
          prefix: prefix,
        ).timeout(const Duration(seconds: 6));
        if (ok) fixed++;
      } catch (e) {
        Telemetry.log('Still offline ($e); temporary numbers kept for now');
        break;
      }
    }
    return fixed;
  }

  /// Commits [ops] in batches of [size] (Firestore allows 500 writes per batch).
  void batched(List<void Function(WriteBatch)> ops, String what, {int size = 450, bool bills = false}) {
    for (var i = 0; i < ops.length; i += size) {
      final batch = db.batch();
      for (final op in ops.skip(i).take(size)) {
        op(batch);
      }
      _fireAndForget(batch.commit(), what, bills: bills);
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
    _batchedPairs(
      [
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
      ],
      'Moving to Trash',
      bills: docs.any((d) => d.reference.parent.id == 'bills'),
    );
  }

  void _batchedPairs(List<void Function(WriteBatch)> ops, String what, {bool bills = false}) =>
      batched(ops, what, size: kTrashBatch, bills: bills);

  /// Puts trashed records back. Customers go first, so a restored bill never
  /// points at a customer that isn't there yet.
  void restoreFromTrash(List<DocumentSnapshot<Map<String, dynamic>>> entries) {
    final ordered = [...entries]
      ..sort(
        (a, b) =>
            (a.data()?['collection'] == 'customers' ? 0 : 1).compareTo(b.data()?['collection'] == 'customers' ? 0 : 1),
      );
    _batchedPairs(
      [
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
      ],
      'Restoring from Trash',
      bills: entries.any((e) => e.data()?['collection'] == 'bills'),
    );
  }

  /// Brings up to [kUpgradeBatch] documents saved under an older schema up to date:
  /// keywords (with name pairs), the birthday of customers, bill payments as a map.
  Future<int> upgrade(String collection) async {
    final q = await col(collection).where('schema', isLessThan: kSchemaVersion).limit(kUpgradeBatch).get();
    if (q.docs.isEmpty) return 0;
    batched([
      for (final d in q.docs)
        (b) {
          final raw = _read(d);
          b.update(d.reference, {
            'keywords': keywordsOf(collection, d.id, raw),
            if ((collection == 'customers' ? Customer.fromMap(d.id, raw).dob : null) case final dob?)
              'birthday': birthdayKey(dob),
            if (collection == 'bills' && raw['payments'] is List)
              'payments': toFirestore({for (final p in Payment.listFrom(raw['payments'])) p.id: p.toMap()}),
            'schema': kSchemaVersion,
            ...audit,
          });
        },
    ], 'Updating older records', size: kUpgradeWriteBatch);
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

// ---------------------------------------------------------------------------

class FirestoreCustomerRepository implements CustomerRepository {
  FirestoreCustomerRepository(FirebaseFirestore db, ShopSession session) : _s = _ShopStore(db, session);
  final _ShopStore _s;

  CollectionReference<Map<String, dynamic>> get _col => _s.col('customers');
  Customer _model(DocumentSnapshot<Map<String, dynamic>> d) => Customer.fromMap(d.id, _read(d));
  List<Customer> _list(QuerySnapshot<Map<String, dynamic>> q) => _readAll(q.docs, _model);

  late final _pages = PagedQuery(_col.orderBy('nameLower'));
  late final _searches = KeywordSearches<Customer>(
    (token, limit) =>
        _col.where('keywords', arrayContains: token).orderBy('nameLower').limit(limit).snapshots().map(_list),
    (c, query) => c.matches(query),
  );

  @override
  Stream<List<Customer>> watchPage({int limit = kPageSize}) =>
      _pages.watch(limit).map((docs) => _readAll(docs, _model));

  @override
  Stream<List<Customer>> search(String query, {int limit = kSearchLimit}) =>
      searchToken(query) == null ? watchPage(limit: limit) : _searches.search(query, limit);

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
  Stream<List<Customer>> watchBirthdays(List<String> days) => days.isEmpty
      ? Stream.value(const [])
      : _col.where('birthday', whereIn: days.take(30).toList()).snapshots().map(_list);

  @override
  Future<Customer> save(Customer customer) async {
    final create = customer.id.isEmpty;
    // The phone's copy is enough to see what changed (it is where the edit started).
    final before = create ? null : await _s.cacheFirst(_col.doc(customer.id));
    final previous = before != null && before.exists ? _model(before) : null;
    final saved = create
        ? Customer.fromMap(_col.doc().id, customer.toMap()..['createdAt'] = DateTime.now().toIso8601String())
        : customer;
    final data = saved.toMap();
    // The save merges, so a date of birth that was removed must be cleared explicitly.
    if (saved.dob == null && previous?.dob != null) {
      data['dob'] = '';
      data['birthday'] = '';
    }
    _fireAndForget(
      _col.doc(saved.id).set(_s.stamped(data, create: create), SetOptions(merge: true)),
      'Customer ${saved.name}',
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
      ], 'Updating ${saved.name}’s bills and prescriptions');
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
  Future<List<Customer>> all() async => _readAll(await _s.allFromServer(_col.orderBy('nameLower')), _model);

  @override
  Future<int> upgradeOldRecords() => _s.upgrade('customers');
}

class FirestorePrescriptionRepository implements PrescriptionRepository {
  FirestorePrescriptionRepository(FirebaseFirestore db, ShopSession session) : _s = _ShopStore(db, session);
  final _ShopStore _s;

  CollectionReference<Map<String, dynamic>> get _col => _s.col('prescriptions');
  Prescription _model(DocumentSnapshot<Map<String, dynamic>> d) => Prescription.fromMap(d.id, _read(d));
  List<Prescription> _list(QuerySnapshot<Map<String, dynamic>> q) => _readAll(q.docs, _model);

  /// One paged list per date range.
  final _pages = <String, PagedQuery>{};
  late final _searches = KeywordSearches<Prescription>(
    (token, limit) => _col
        .where('keywords', arrayContains: token)
        .orderBy('date', descending: true)
        .limit(limit)
        .snapshots()
        .map(_list),
    (r, query) => r.matches(query),
  );

  @override
  Stream<List<Prescription>> watchRecent({int limit = kPageSize, DateTime? from, DateTime? to}) {
    final start = from == null ? null : DateTime(from.year, from.month, from.day);
    final end = to == null ? null : DateTime(to.year, to.month, to.day + 1);
    final pages = _pages['$start|$end'] ??= () {
      Query<Map<String, dynamic>> q = _col;
      if (start != null) q = q.where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(start));
      if (end != null) q = q.where('date', isLessThan: Timestamp.fromDate(end));
      return PagedQuery(q.orderBy('date', descending: true));
    }();
    return pages.watch(limit).map((docs) => _readAll(docs, _model));
  }

  @override
  Stream<List<Prescription>> search(String query, {int limit = kSearchLimit}) =>
      searchToken(query) == null ? watchRecent(limit: limit) : _searches.search(query, limit);

  @override
  Stream<List<Prescription>> watchForCustomer(String customerId) =>
      _col.where('customerId', isEqualTo: customerId).orderBy('date', descending: true).snapshots().map(_list);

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
    String? prefix;
    if (create) {
      prefix = (await _s.settings()).rxPrefix;
      saved = Prescription.fromMap(_col.doc().id, rx.toMap()..['rxNo'] = _s.temporaryNumber(prefix));
    }
    final ref = _col.doc(saved.id);
    // An edit never sends the number: it may have just become permanent, and
    // writing back the copy's temporary one would be refused.
    if (!create && saved.hasTemporaryNumber) {
      // The copy was made before the permanent number arrived: keep the one stored,
      // so the search keywords carry it.
      final stored = await _s.cachedOrNull(ref);
      final storedNo = stored?.data()?['rxNo'];
      if (storedNo is String && storedNo != saved.rxNo) {
        saved = Prescription.fromMap(saved.id, saved.toMap()..['rxNo'] = storedNo);
      }
    }
    final body = saved.toMap();
    if (!create) body.remove('rxNo');
    final write = ref.set({
      ..._s.stamped(body, create: create),
      if (create) 'numberPending': true,
    }, SetOptions(merge: true));
    _fireAndForget(write, create ? 'New prescription' : 'Prescription ${saved.rxNo}');
    if (prefix != null) _s.numberOnceSaved(write, ref, counter: 'rx', field: 'rxNo', prefix: prefix);
    return saved;
  }

  @override
  Future<bool> replacePhoto(String id, String from, String to) {
    final ref = _col.doc(id);
    // A transaction reads the server's latest copy, so nothing else is overwritten.
    return _s.db.runTransaction((t) async {
      final d = await t.get(ref);
      final paths = [for (final p in (d.data()?['photoPaths'] as List?) ?? const []) '$p'];
      final i = paths.indexOf(from);
      if (!d.exists || i < 0) return false;
      paths[i] = to;
      t.update(ref, {'photoPaths': paths, ..._s.audit});
      return true;
    });
  }

  @override
  Future<void> delete(String id) async => _s.moveToTrash([await _col.doc(id).get()], groupId: id);

  @override
  Future<int?> count() => _s.count(_col);

  @override
  Future<List<Prescription>> all() async =>
      _readAll(await _s.allFromServer(_col.orderBy('date', descending: true)), _model);

  @override
  Future<int> upgradeOldRecords() => _s.upgrade('prescriptions');

  @override
  Future<int> finalizePendingNumbers() => _s.finalizePending(collection: 'prescriptions', counter: 'rx', field: 'rxNo');

  @override
  Future<String?> previewNextNumber() async => _s.peekNumber('rx', (await _s.settings()).rxPrefix);
}

class FirestoreBillRepository implements BillRepository {
  FirestoreBillRepository(FirebaseFirestore db, ShopSession session) : _s = _ShopStore(db, session);
  final _ShopStore _s;

  CollectionReference<Map<String, dynamic>> get _col => _s.col('bills');
  Bill _model(DocumentSnapshot<Map<String, dynamic>> d) {
    final raw = _read(d);
    final bill = Bill.fromMap(d.id, raw);
    _repairTotals(d, bill, raw);
    return bill;
  }

  List<Bill> _list(QuerySnapshot<Map<String, dynamic>> q) => _readAll(q.docs, _model);
  static int _newestFirst(Bill a, Bill b) => b.date.compareTo(a.date);

  /// Bills whose totals were repaired this session (id → the updatedAt repaired), so a
  /// repair is sent once even though the bill appears in several lists.
  static final _repaired = <String, Object?>{};

  /// Two phones changing a bill at the same moment can leave its stored total, balance
  /// or payment days out of step with its items and payments (each phone worked them
  /// out from what it had). Lists and the dues query rely on them, so the first phone
  /// to read the server's copy puts them right. Only the derived fields are written.
  void _repairTotals(DocumentSnapshot<Map<String, dynamic>> d, Bill bill, Map<String, dynamic> raw) {
    if (d.metadata.hasPendingWrites || d.metadata.isFromCache) return;
    if (!billTotalsStale(bill, raw)) return;
    final stamp = raw['updatedAt'];
    if (_repaired.containsKey(d.id) && _repaired[d.id] == stamp) return;
    _repaired[d.id] = stamp;
    _fireAndForget(
      d.reference.update({
        'total': bill.total,
        'balance': bill.balance,
        'hasDue': bill.hasDue,
        'paymentDays': {for (final p in bill.payments) dayKey(p.date)}.toList(),
        ..._s.audit,
      }),
      'Bill ${bill.billNo} totals',
      bills: true,
    );
  }

  /// Bills owed: delivered, money still to collect.
  Query<Map<String, dynamic>> get _owed =>
      _col.where('hasDue', isEqualTo: true).where('status', isEqualTo: OrderStatus.delivered.name);

  /// One paged list per status (null: every bill), and the bills owed.
  final _pages = <OrderStatus?, PagedQuery>{};
  late final _duePages = PagedQuery(_owed.orderBy('date', descending: true));
  late final _searches = KeywordSearches<Bill>(
    (token, limit) => _col
        .where('keywords', arrayContains: token)
        .orderBy('date', descending: true)
        .limit(limit)
        .snapshots()
        .map(_list),
    (b, query) => b.matches(query),
  );

  @override
  Stream<List<Bill>> watchRecent({int limit = kPageSize, OrderStatus? status}) {
    final pages = _pages[status] ??= PagedQuery(
      (status == null ? _col : _col.where('status', isEqualTo: status.name)).orderBy('date', descending: true),
    );
    return pages.watch(limit).map((docs) => _readAll(docs, _model));
  }

  @override
  Stream<List<Bill>> search(String query, {int limit = kSearchLimit}) =>
      searchToken(query) == null ? watchRecent(limit: limit) : _searches.search(query, limit);

  @override
  Stream<List<Bill>> watchDue({int limit = kPageSize}) => _duePages.watch(limit).map((docs) => _readAll(docs, _model));

  @override
  Stream<List<Bill>> watchDueFor(List<String> customerIds) {
    final ids = customerIds.toSet().toList();
    if (ids.isEmpty) return Stream.value(const []);
    return concatLatest([
      for (var i = 0; i < ids.length; i += kDueChunk)
        _col
            .where('customerId', whereIn: ids.sublist(i, min(i + kDueChunk, ids.length)))
            .where('hasDue', isEqualTo: true)
            .snapshots()
            .map(_list),
    ], (b) => b.id);
  }

  @override
  Stream<List<Bill>> watchOpenOrders() => _col
      .where('status', whereIn: [OrderStatus.ordered.name, OrderStatus.inLab.name, OrderStatus.ready.name])
      .orderBy('date', descending: true)
      .limit(kMaxOpenOrders)
      .snapshots()
      .map(_list);

  @override
  Future<BillTotals> totals() async {
    final owed = _owed;
    final ready = _col.where('status', isEqualTo: OrderStatus.ready.name);
    final making = _col.where('status', whereIn: [OrderStatus.ordered.name, OrderStatus.inLab.name]);
    try {
      // Counted by the server: about one read per query, however many bills match.
      final (o, r, m) = await (
        owed.aggregate(fs.count(), fs.sum('balance')).get(),
        ready.count().get(),
        making.count().get(),
      ).wait.timeout(const Duration(seconds: 8));
      return BillTotals(
        dueBills: o.count ?? 0,
        pendingDues: o.getSum('balance') ?? 0,
        readyOrders: r.count ?? 0,
        inProgressOrders: m.count ?? 0,
      );
    } catch (e) {
      // Counting needs the server. Offline, work them out from the phone's copy: what
      // this phone has seen of the shop, and everything it changed itself.
      Telemetry.log('Totals from the phone ($e)');
      Future<List<Bill>> local(Query<Map<String, dynamic>> q) async =>
          _readAll((await q.get(const GetOptions(source: Source.cache))).docs, _model);
      final (lo, lr, lm) = await (local(owed), local(ready), local(making)).wait;
      return BillTotals(
        dueBills: lo.length,
        pendingDues: lo.fold(0.0, (s, b) => s + b.balance),
        readyOrders: lr.length,
        inProgressOrders: lm.length,
      );
    }
  }

  @override
  Stream<void> get changes => _billWrites.stream;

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
  Stream<List<Bill>> watchForCustomer(String customerId) =>
      _col.where('customerId', isEqualTo: customerId).orderBy('date', descending: true).snapshots().map(_list);

  @override
  Stream<Bill?> watch(String id) => _col.doc(id).snapshots().map((d) => d.exists ? _model(d) : null);

  @override
  Future<Bill?> get(String id) async {
    final d = await _col.doc(id).get();
    return d.exists ? _model(d) : null;
  }

  @override
  Future<Bill> save(Bill bill, {Bill? original}) async {
    if (bill.id.isNotEmpty) return _update(bill, original);
    final prefix = (await _s.settings()).billPrefix;
    final saved = Bill.fromMap(_col.doc().id, bill.toMap()..['billNo'] = _s.temporaryNumber(prefix));
    final ref = _col.doc(saved.id);
    final write = ref.set({..._s.stamped(saved.toMap(), create: true), 'numberPending': true});
    _fireAndForget(write, 'New order', bills: true);
    _s.numberOnceSaved(write, ref, counter: 'bill', field: 'billNo', prefix: prefix);
    return saved;
  }

  /// Writes only what changed since [original] (see [BillPatch]): changed fields by
  /// name, and each added or removed payment under its own id. The version goes up
  /// only when an edit field changed; the rules refuse it if [original] is out of date.
  Future<Bill> _update(Bill bill, Bill? original) async {
    if (original == null) throw ArgumentError('Updating a bill needs the copy it was changed from');
    final patch = BillPatch(original, bill);
    if (patch.isEmpty) return bill;
    final ref = _col.doc(bill.id);
    // The phone's copy, so the result shows payments other phones added meanwhile.
    DocumentSnapshot<Map<String, dynamic>>? cached;
    try {
      cached = await ref.get(const GetOptions(source: Source.cache));
    } catch (_) {
      cached = null; // Not on this phone yet; the server's copy is used when it lands.
    }
    final raw = cached != null && cached.exists ? _read(cached) : null;
    final current = raw == null ? original : Bill.fromMap(bill.id, raw);
    final result = patch.applyTo(current);

    final body = <String, Object?>{
      for (final e in patch.fields.entries) e.key: toFirestore(e.value, e.key),
      if (patch.version != null) 'version': patch.version,
      // Derived fields, worked out from this phone's copy. If another phone changed the
      // bill at the same time, the next read of the server's copy repairs them.
      'total': result.total,
      'balance': result.balance,
      'hasDue': result.hasDue,
      ..._s.audit,
    };
    if (raw != null && raw['payments'] is List) {
      // Saved before payment ids: store every payment under its id in one go (schema 3).
      body['payments'] = toFirestore({for (final p in result.payments) p.id: p.toMap()});
      body['paymentDays'] = {for (final p in result.payments) dayKey(p.date)}.toList();
    } else {
      for (final p in patch.added) {
        body['payments.${p.id}'] = toFirestore(p.toMap());
      }
      for (final id in patch.removed) {
        body['payments.$id'] = FieldValue.delete();
      }
      if (patch.added.isNotEmpty) {
        body['paymentDays'] = FieldValue.arrayUnion({for (final p in patch.added) dayKey(p.date)}.toList());
      } else if (patch.removed.isNotEmpty) {
        body['paymentDays'] = {for (final p in result.payments) dayKey(p.date)}.toList();
      }
    }
    _fireAndForget(ref.update(body), 'Bill ${bill.billNo}', bills: true);
    return result;
  }

  @override
  Future<void> delete(String id) async => _s.moveToTrash([await _col.doc(id).get()], groupId: id);

  @override
  Future<int?> count() => _s.count(_col);

  @override
  Future<List<Bill>> all() async => _readAll(await _s.allFromServer(_col.orderBy('date', descending: true)), _model);

  @override
  Future<int> upgradeOldRecords() => _s.upgrade('bills');

  @override
  Future<int> finalizePendingNumbers() => _s.finalizePending(collection: 'bills', counter: 'bill', field: 'billNo');

  @override
  Future<String?> previewNextNumber() async => _s.peekNumber('bill', (await _s.settings()).billPrefix);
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
  Stream<List<TrashEntry>> watch() =>
      _s.trash.orderBy('deletedAt', descending: true).limit(500).snapshots().map((q) => q.docs.map(_entry).toList());

  @override
  Future<void> restore(String groupId) async {
    final entries = <String, DocumentSnapshot<Map<String, dynamic>>>{for (final d in await _group(groupId)) d.id: d};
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
    _s.batched([for (final d in docs) (b) => b.delete(d.reference)], 'Deleting from Trash');
  }

  @override
  Future<void> empty() async {
    final docs = (await _s.trash.get()).docs;
    _s.batched([for (final d in docs) (b) => b.delete(d.reference)], 'Emptying the Trash');
  }

  @override
  Future<int> purgeExpired({DateTime? now}) async {
    final cutoff = (now ?? DateTime.now()).subtract(kTrashKeep);
    final docs = (await _s.trash.where('deletedAt', isLessThan: Timestamp.fromDate(cutoff)).limit(400).get()).docs;
    _s.batched([for (final d in docs) (b) => b.delete(d.reference)], 'Trash clean-up');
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
  Future<void> save(ShopSettings settings) async =>
      _fireAndForget(_s.shop.set({...settings.toMap(), ..._s.audit}, SetOptions(merge: true)), 'Shop details');

  @override
  Future<void> savePriceList(List<PriceItem> items) async => _fireAndForget(
    _s.shop.update({
      'priceList': [for (final i in items.take(kMaxPriceItems)) i.toMap()],
      ..._s.audit,
    }),
    'Price list',
  );
}
