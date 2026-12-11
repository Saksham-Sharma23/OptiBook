import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/background_sync.dart' show upgradeAll;
import 'package:optibook/data/repositories/firestore_repositories.dart';
import 'package:optibook/data/repositories/repositories.dart';
import 'package:optibook/data/session.dart';

// T-007: older records are upgraded in small batches, and a session stops asking once
// it has found the last of them (it used to resend the same upgrade up to 20 times).

/// Counts the write batches the app commits.
class CountingFirestore extends FakeFirebaseFirestore {
  int batches = 0;

  @override
  WriteBatch batch() {
    batches++;
    return super.batch();
  }
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

const session = ShopSession(shopId: 'shopA', uid: 'owner1');

void main() {
  group('upgrading older records', () {
    late CountingFirestore db;
    late FirestoreCustomerRepository customers;

    setUp(() {
      db = CountingFirestore();
      customers = FirestoreCustomerRepository(db, session);
    });

    Future<void> addOld(int n) async {
      for (var i = 0; i < n; i++) {
        await db.doc('shops/shopA/customers/old$i').set({
          'name': 'Old Timer $i', 'nameLower': 'old timer $i', 'mobile': '91111111${i.toString().padLeft(2, '0')}',
          'dob': '1980-03-${(i % 28 + 1).toString().padLeft(2, '0')}',
          'createdAt': Timestamp.fromDate(DateTime(2025)), 'schema': 3,
        });
      }
    }

    test('25 old records go in batches of at most $kUpgradeWriteBatch, and all are upgraded', () async {
      await addOld(25);
      db.batches = 0;
      expect(await customers.upgradeOldRecords(), 25);
      await settle();
      expect(db.batches, 3, reason: '10 + 10 + 5');
      final all = await db.collection('shops/shopA/customers').get();
      expect(all.docs.map((d) => d.data()['schema']).toSet(), {kSchemaVersion});
      expect(all.docs.every((d) => d.data()['birthday'] is String), isTrue, reason: 'schema 4 adds the birthday');
      expect(await customers.upgradeOldRecords(), 0);
    });

    test('nothing old: no batch at all', () async {
      db.batches = 0;
      expect(await customers.upgradeOldRecords(), 0);
      expect(db.batches, 0);
    });
  });

  group('upgradeAll', () {
    Future<List<int>> run(List<int> found) async {
      final calls = <int>[];
      var i = 0;
      await upgradeAll(() async {
        final n = i < found.length ? found[i] : 0;
        i++;
        calls.add(n);
        return n;
      });
      return calls;
    }

    test('stops after a call that found less than a full page', () async {
      expect(await run([3]), [3], reason: 'the 3 found were the last: no second read of the same records');
      expect(await run([0]), [0]);
    });

    test('keeps going while full pages are found', () async {
      expect(await run([kUpgradeBatch, kUpgradeBatch, 7]), [kUpgradeBatch, kUpgradeBatch, 7]);
    });

    test('never more than 20 calls in a session', () async {
      expect((await run(List.filled(50, kUpgradeBatch))).length, 20);
    });
  });
}
