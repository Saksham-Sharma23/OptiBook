// T-007 QA: older records are upgraded in batches of at most kUpgradeWriteBatch in every
// collection (customers, prescriptions, bills), every old record is upgraded, a refused
// upgrade is not asked for again in the same session, and nothing is written when no
// record is old.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/auth/auth_controller.dart';
import 'package:optibook/data/auth/auth_service.dart';
import 'package:optibook/data/background_sync.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/data/repositories/firestore_repositories.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';
import 'package:optibook/data/repositories/repositories.dart';
import 'package:optibook/data/session.dart';
import 'package:optibook/data/sync_status.dart';

/// Records the number of writes in every batch the app commits, and can refuse a
/// batch the way the cloud does (permission-denied, nothing applied).
class RecordingFirestore extends FakeFirebaseFirestore {
  final batchSizes = <int>[];

  /// A batch writing any of these document ids is refused.
  Set<String> refuseIds = {};
  bool refuseAll = false;

  @override
  WriteBatch batch() => _RecordingBatch(this, super.batch());
}

class _RecordingBatch implements WriteBatch {
  _RecordingBatch(this.db, this.inner);
  final RecordingFirestore db;
  final WriteBatch inner;
  final ids = <String>[];

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    ids.add(document.id);
    inner.set(document, data, options);
  }

  @override
  void update<T>(DocumentReference<T> document, T data) {
    ids.add(document.id);
    inner.update(document, data);
  }

  @override
  void delete(DocumentReference document) {
    ids.add(document.id);
    inner.delete(document);
  }

  @override
  Future<void> commit() async {
    db.batchSizes.add(ids.length);
    if (db.refuseAll || ids.any(db.refuseIds.contains)) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
    }
    return inner.commit();
  }
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 50));

const session = ShopSession(shopId: 'shopA', uid: 'owner1');
const staff = ShopSession(shopId: 'shopA', uid: 'staff1');

Timestamp ts(DateTime d) => Timestamp.fromDate(d);

void main() {
  late RecordingFirestore db;
  late FirestoreCustomerRepository customers;
  late FirestorePrescriptionRepository rxs;
  late FirestoreBillRepository bills;

  setUp(() {
    db = RecordingFirestore();
    customers = FirestoreCustomerRepository(db, session);
    rxs = FirestorePrescriptionRepository(db, session);
    bills = FirestoreBillRepository(db, session);
  });

  Future<Map<String, dynamic>> raw(String path) async => (await db.doc('shops/shopA/$path').get()).data()!;
  Future<List<Map<String, dynamic>>> all(String collection) async =>
      [for (final d in (await db.collection('shops/shopA/$collection').get()).docs) d.data()];

  Future<void> oldCustomers(int n, {int schema = 3}) async {
    for (var i = 0; i < n; i++) {
      await db.doc('shops/shopA/customers/c$i').set({
        'name': 'Old Timer $i', 'nameLower': 'old timer $i', 'mobile': '9111111${i.toString().padLeft(3, '0')}',
        'createdAt': ts(DateTime(2025)), 'createdBy': 'owner1', 'schema': schema,
      });
    }
  }

  Future<void> oldRxs(int n) async {
    for (var i = 0; i < n; i++) {
      await db.doc('shops/shopA/prescriptions/r$i').set({
        'rxNo': 'RX-${(i + 1).toString().padLeft(4, '0')}', 'customerId': 'c$i', 'customerName': 'Sita Devi',
        'customerMobile': '9222222222', 'date': ts(DateTime(2025, 1, 31, 23, 59)),
        'right': {'sph': -1.25, 'cyl': -0.5, 'axis': 90}, 'left': {'sph': -1.0},
        'createdBy': 'owner1', 'schema': 2,
      });
    }
  }

  /// Bills saved before payment ids: payments are a list.
  Future<void> oldBills(int n) async {
    for (var i = 0; i < n; i++) {
      await db.doc('shops/shopA/bills/b$i').set({
        'billNo': 'INV-${(i + 1).toString().padLeft(4, '0')}', 'customerId': 'c$i', 'customerName': 'राम कुमार',
        'customerMobile': '9333333333', 'date': ts(DateTime(2025, 2, 28)),
        'items': [
          {'name': 'Frame', 'category': 'frame', 'qty': 1, 'rate': 1999.5},
        ],
        'discountType': 'percent', 'discountValue': 10,
        'payments': [
          {'amount': 1000, 'mode': 'cash', 'date': ts(DateTime(2025, 2, 28, 23, 59))},
          {'amount': 799.55, 'mode': 'upi', 'date': ts(DateTime(2025, 3, 1, 0, 1))},
        ],
        'status': 'delivered', 'version': 3, 'createdBy': 'owner1', 'schema': 2,
      });
    }
  }

  group('AC1: every collection writes its upgrade in batches of at most $kUpgradeWriteBatch', () {
    test('customers, prescriptions and bills', () async {
      await oldCustomers(25);
      await oldRxs(11);
      await oldBills(21);
      db.batchSizes.clear();

      expect(await customers.upgradeOldRecords(), 25);
      await settle();
      expect(db.batchSizes, [10, 10, 5]);

      db.batchSizes.clear();
      expect(await rxs.upgradeOldRecords(), 11);
      await settle();
      expect(db.batchSizes, [10, 1]);

      db.batchSizes.clear();
      expect(await bills.upgradeOldRecords(), 21);
      await settle();
      expect(db.batchSizes, [10, 10, 1]);
    });

    test('a full page ($kUpgradeBatch old records) goes in ${kUpgradeBatch ~/ kUpgradeWriteBatch} batches', () async {
      await oldCustomers(kUpgradeBatch);
      db.batchSizes.clear();
      expect(await customers.upgradeOldRecords(), kUpgradeBatch);
      await settle();
      expect(db.batchSizes, hasLength(kUpgradeBatch ~/ kUpgradeWriteBatch));
      expect(db.batchSizes.every((n) => n <= kUpgradeWriteBatch), isTrue);
    });
  });

  group('AC2: every old record is upgraded', () {
    test('prescriptions in several batches get keywords and schema; the rest is kept', () async {
      await oldRxs(12);
      expect(await rxs.upgradeOldRecords(), 12);
      await settle();
      for (final r in await all('prescriptions')) {
        expect(r['schema'], kSchemaVersion);
        expect(r['keywords'], containsAll(['sita', 'sita devi', 'devi sita', '2222']));
        expect(r['keywords'], contains((r['rxNo'] as String).toLowerCase()));
        expect(r['right'], {'sph': -1.25, 'cyl': -0.5, 'axis': 90});
        expect(r['date'], ts(DateTime(2025, 1, 31, 23, 59)), reason: 'a date just before midnight is not moved');
        expect(r['createdBy'], 'owner1');
        expect(r['updatedBy'], 'owner1');
      }
      expect(await rxs.search('sita devi').first, hasLength(12));
    });

    test('bills whose payments are still a list get a payment map; money and version unchanged', () async {
      await oldBills(13);
      expect(await bills.upgradeOldRecords(), 13);
      await settle();
      for (var i = 0; i < 13; i++) {
        final r = await raw('bills/b$i');
        expect(r['schema'], kSchemaVersion);
        final payments = r['payments'] as Map;
        expect(payments.keys, unorderedEquals(['p0', 'p1']));
        expect(payments['p0'], {'amount': 1000, 'mode': 'cash', 'date': ts(DateTime(2025, 2, 28, 23, 59))});
        expect(payments['p1'], {'amount': 799.55, 'mode': 'upi', 'date': ts(DateTime(2025, 3, 1, 0, 1))});
        expect(r['version'], 3, reason: 'the rules refuse a version change without an edit');
        expect(r['billNo'], 'INV-${(i + 1).toString().padLeft(4, '0')}');
        expect(r['keywords'], containsAll(['राम', 'राम कुमार', 'कुमार राम', '3333', 'inv-${(i + 1).toString().padLeft(4, '0')}']));
        expect(r['createdBy'], 'owner1');
        final bill = (await bills.get('b$i'))!;
        // 1999.50 less 10% = 1799.55; paid 1000 + 799.55.
        expect(bill.total, closeTo(1799.55, 0.001));
        expect(bill.balance, closeTo(0, 0.001));
        expect(bill.payments.map((p) => p.id), ['p0', 'p1']);
      }
      expect(await bills.search('राम कुमार').first, hasLength(13));
    });

    test('a bill already holding a payment map keeps it as it is', () async {
      await db.doc('shops/shopA/bills/m').set({
        'billNo': 'INV-0100', 'customerId': 'c1', 'customerName': 'Asha Rao', 'date': ts(DateTime(2025, 6, 1)),
        'payments': {
          'x1': {'amount': 500, 'mode': 'card', 'date': ts(DateTime(2025, 6, 1))},
        },
        'createdBy': 'owner1', 'schema': 3,
      });
      expect(await bills.upgradeOldRecords(), 1);
      await settle();
      final r = await raw('bills/m');
      expect(r['schema'], kSchemaVersion);
      expect(r['payments'], {
        'x1': {'amount': 500, 'mode': 'card', 'date': ts(DateTime(2025, 6, 1))},
      });
    });

    test('a bill still on its temporary offline number keeps it and stays pending', () async {
      await db.doc('shops/shopA/bills/t').set({
        'billNo': 'INV-T-7F3K', 'numberPending': true, 'customerId': 'c1', 'customerName': 'Asha Rao',
        'date': ts(DateTime(2025, 6, 1)), 'payments': <Object>[], 'createdBy': 'owner1', 'schema': 2,
      });
      expect(await bills.upgradeOldRecords(), 1);
      await settle();
      final r = await raw('bills/t');
      expect(r['billNo'], 'INV-T-7F3K');
      expect(r['numberPending'], isTrue);
      expect(r['keywords'], contains('inv-t-7f3k'));
      expect(r['payments'], <String, Object?>{});
    });

    test('customers: Hindi names, leap-day and month-end birthdays, and no date of birth', () async {
      Future<void> old(String id, String name, String? dob) => db.doc('shops/shopA/customers/$id').set({
        'name': name, 'nameLower': name.toLowerCase(), 'mobile': '9444444444',
        'dob': ?dob, 'createdBy': 'owner1', 'schema': 1,
      });
      await old('leap', 'सीता देवी', '1992-02-29');
      await old('dec', 'Ravi Shankar Prasad', '1990-12-31');
      await old('none', 'Asha', null);
      await old('empty', 'Mohan Lal', '');
      expect(await customers.upgradeOldRecords(), 4);
      await settle();

      final leap = await raw('customers/leap');
      expect(leap['birthday'], '02-29');
      expect(leap['keywords'], containsAll(['सीता', 'सीता देवी', 'देवी सीता']));
      expect((await raw('customers/dec'))['birthday'], '12-31');
      expect((await raw('customers/none')).containsKey('birthday'), isFalse);
      expect((await raw('customers/empty')).containsKey('birthday'), isFalse);
      for (final c in await all('customers')) {
        expect(c['schema'], kSchemaVersion);
        expect((c['keywords'] as List).length, lessThanOrEqualTo(100), reason: 'the rules allow 100 keywords');
      }
      expect(await customers.watchBirthdays(['02-29', '12-31']).first, hasLength(2));
    });

    test('a staff phone upgrades too, keeping who created the record', () async {
      await oldCustomers(3);
      final byStaff = FirestoreCustomerRepository(db, staff);
      expect(await byStaff.upgradeOldRecords(), 3);
      await settle();
      for (final c in await all('customers')) {
        expect(c['schema'], kSchemaVersion);
        expect(c['createdBy'], 'owner1');
        expect(c['updatedBy'], 'staff1');
      }
    });

    test('$kUpgradeBatch + 1 old records: upgradeAll reads two pages and upgrades them all', () async {
      await oldCustomers(kUpgradeBatch + 1);
      final found = <int>[];
      await upgradeAll(() async {
        final n = await customers.upgradeOldRecords();
        found.add(n);
        await settle();
        return n;
      });
      expect(found, [kUpgradeBatch, 1]);
      expect((await all('customers')).where((c) => c['schema'] != kSchemaVersion), isEmpty);
    });

    test('one record the cloud refuses costs only its own batch', () async {
      await oldCustomers(25);
      db.refuseIds = {'c3'};
      expect(await customers.upgradeOldRecords(), 25);
      await settle();
      final left = [for (final d in (await db.collection('shops/shopA/customers').get()).docs) if (d.data()['schema'] != kSchemaVersion) d.id];
      // The nine records in c3's batch wait with it; the other fifteen are upgraded.
      expect(left, hasLength(kUpgradeWriteBatch));
      expect(left, contains('c3'));
    });
  });

  group('AC3: a refused upgrade is not sent again', () {
    test('all batches refused: one call, one read of the old records, a message per batch', () async {
      await oldCustomers(25);
      db.refuseAll = true;
      db.batchSizes.clear();
      final failures = <WriteFailure>[];
      final sub = WriteTracker.instance.failures.listen(failures.add);
      addTearDown(sub.cancel);

      var calls = 0;
      await upgradeAll(() {
        calls++;
        return customers.upgradeOldRecords();
      });
      await settle();

      expect(calls, 1);
      expect(db.batchSizes, [10, 10, 5]);
      expect((await all('customers')).every((c) => c['schema'] == 3), isTrue, reason: 'nothing applied');
      expect(failures, hasLength(3));
      expect(failures.map((f) => f.what).toSet(), {'Updating older records'});
      expect(failures.first.message, contains('the cloud refused it'));
    });

    testWidgets('BackgroundSync tidies once per session, for all three collections', (tester) async {
      final c = _Counting([kUpgradeBatch, kUpgradeBatch, 5]);
      final r = _Counting([0]);
      final b = _Counting([3]);
      final memory = MemoryDatabase();
      final billRepo = _Bills(memory, b);
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith(_SwitchAuth.new),
          customerRepositoryProvider.overrideWithValue(_Customers(memory, c)),
          prescriptionRepositoryProvider.overrideWithValue(_Rxs(memory, r)),
          billRepositoryProvider.overrideWithValue(billRepo),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const BackgroundSync(child: SizedBox()),
        ),
      );

      (container.read(authControllerProvider.notifier) as _SwitchAuth).signIn();
      await tester.pump();
      await tester.runAsync(settle);
      await tester.pump();
      expect([c.calls, r.calls, b.calls], [3, 1, 1], reason: 'customers: two full pages, then a partial one');
      expect(billRepo.syncs, 1);

      // Coming back to the app in the same session does not ask again.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.runAsync(settle);
      await tester.pump();
      expect(billRepo.syncs, 2, reason: 'background sync did run again');
      expect([c.calls, r.calls, b.calls], [3, 1, 1]);

      await tester.pumpWidget(const SizedBox()); // stops the 2-minute timer
    });
  });

  group('AC4: no old records, no batch and no write', () {
    test('in any collection, with current and newer records present', () async {
      await db.doc('shops/shopA/customers/now').set({
        'name': 'Asha', 'mobile': '9000000000', 'schema': kSchemaVersion, 'updatedBy': 'someone',
      });
      await db.doc('shops/shopA/customers/newer').set({
        'name': 'Ravi', 'mobile': '9000000001', 'schema': kSchemaVersion + 1, 'updatedBy': 'someone',
      });
      await db.doc('shops/shopA/bills/newer').set({
        'billNo': 'INV-0001', 'customerId': 'c', 'payments': [], 'schema': kSchemaVersion + 1, 'updatedBy': 'someone',
      });
      db.batchSizes.clear();

      expect(await customers.upgradeOldRecords(), 0);
      expect(await rxs.upgradeOldRecords(), 0);
      expect(await bills.upgradeOldRecords(), 0);
      await settle();

      expect(db.batchSizes, isEmpty);
      expect((await raw('customers/now'))['updatedBy'], 'someone');
      expect((await raw('customers/newer'))['schema'], kSchemaVersion + 1, reason: 'a newer record is never downgraded');
      expect((await raw('bills/newer'))['payments'], isA<List>());
    });

    test('demo mode: one call per collection, nothing to do', () async {
      final demo = MemoryDatabase();
      for (final upgrade in [
        MemoryCustomerRepository(demo).upgradeOldRecords,
        MemoryPrescriptionRepository(demo).upgradeOldRecords,
        MemoryBillRepository(demo).upgradeOldRecords,
      ]) {
        var calls = 0;
        await upgradeAll(() {
          calls++;
          return upgrade();
        });
        expect(calls, 1);
      }
    });
  });
}

/// Answers `upgradeOldRecords` from a script and counts the calls.
class _Counting {
  _Counting(this.script);
  final List<int> script;
  int calls = 0;
  Future<int> next() async {
    final n = calls < script.length ? script[calls] : 0;
    calls++;
    return n;
  }
}

class _Customers extends MemoryCustomerRepository {
  _Customers(super.db, this.counting);
  final _Counting counting;
  @override
  Future<int> upgradeOldRecords() => counting.next();
}

class _Rxs extends MemoryPrescriptionRepository {
  _Rxs(super.db, this.counting);
  final _Counting counting;
  @override
  Future<int> upgradeOldRecords() => counting.next();
}

class _Bills extends MemoryBillRepository {
  _Bills(super.db, this.counting);
  final _Counting counting;
  int syncs = 0;
  @override
  Future<int> upgradeOldRecords() => counting.next();
  @override
  Future<int> finalizePendingNumbers() async {
    syncs++;
    return 0;
  }
}

/// Signed out at first; [signIn] moves to a shop session, as a real sign-in does.
class _SwitchAuth extends AuthController {
  @override
  AuthStage build() => const SignedOut();

  void signIn() => state = const SignedIn(AuthUser(uid: 'owner1'), session);
}
