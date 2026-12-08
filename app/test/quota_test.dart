import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/models/customer.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/data/repositories/firestore_repositories.dart';
import 'package:optibook/data/repositories/live_query.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';
import 'package:optibook/data/search.dart';
import 'package:optibook/data/session.dart';

// The free plan's daily reads are shared by every shop, and a Firestore listener is
// charged for each record it delivers when it starts. These tests pin down the ways
// the app avoids reading the same records twice.

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  group('Show more (PagedQuery)', () {
    late FakeFirebaseFirestore db;
    late PagedQuery pages;

    setUp(() => db = FakeFirebaseFirestore());

    /// Records 1…[count], newest (highest n) first.
    Future<void> seed(int count) async {
      for (var n = 1; n <= count; n++) {
        await db.collection('items').doc('i$n').set({'n': n});
      }
      pages = PagedQuery(db.collection('items').orderBy('n', descending: true), size: 10);
    }

    List<int> ns(List<Doc> docs) => [for (final d in docs) d['n'] as int];

    test('each longer list holds every record once, in order', () async {
      await seed(25);
      expect(ns(await pages.watch(10).first), [for (var n = 25; n > 15; n--) n]);
      // The first page has to have loaded before a second one can follow it.
      final first = pages.watch(10).listen((_) {});
      await settle();
      expect(ns(await pages.watch(20).first), [for (var n = 25; n > 5; n--) n]);
      await first.cancel();
    });

    test('a longer list reuses the pages already open instead of opening them again', () async {
      await seed(35);
      final p1 = pages.watch(10).listen((_) {});
      await settle();
      final p2 = pages.watch(20).listen((_) {});
      await settle();
      expect(pages.openPages, 3, reason: 'page 1 alone, then page 1 to its end and page 2');

      final p3 = pages.watch(30).listen((_) {});
      await settle();
      expect(pages.openPages, 4, reason: '"Show more" opened only page 3');

      await p1.cancel();
      await p2.cancel();
      await settle();
      expect(pages.openPages, 3, reason: 'the 30-long list still uses its three pages');
      await p3.cancel();
      await settle();
      expect(pages.openPages, 0, reason: 'nothing left listening');
    });

    test('a new record at the top while showing more never pushes one out of the list', () async {
      await seed(25);
      final first = pages.watch(10).listen((_) {});
      await settle();
      final seen = <List<int>>[];
      final sub = pages.watch(20).listen((d) => seen.add(ns(d)));
      await settle();
      expect(seen.last, hasLength(20));

      await db.collection('items').doc('i26').set({'n': 26});
      await db.collection('items').doc('i27').set({'n': 27});
      await settle();
      expect(seen.last, [for (var n = 27; n > 5; n--) n], reason: 'the two new ones on top, nothing missing');
      await sub.cancel();
      await first.cancel();
    });

    test('a record removed from page 1 leaves no gap and no repeat', () async {
      await seed(25);
      final first = pages.watch(10).listen((_) {});
      await settle();
      final seen = <List<int>>[];
      final sub = pages.watch(20).listen((d) => seen.add(ns(d)));
      await settle();

      await db.collection('items').doc('i20').delete();
      await settle();
      expect(seen.last, [for (var n = 25; n > 5; n--) if (n != 20) n]);
      expect(seen.last.toSet(), hasLength(seen.last.length));
      await sub.cancel();
      await first.cancel();
    });

    test('a list shorter than a page reads only what it shows', () async {
      await seed(25);
      expect(ns(await pages.watch(5).first), [25, 24, 23, 22, 21]);
    });
  });

  group('Search as you type (KeywordSearches)', () {
    final people = ['Ramesh Kumar', 'Ramya Iyer', 'Rakesh Jain', 'Priya Sharma'];
    late int queries;
    late KeywordSearches<String> searches;

    setUp(() {
      queries = 0;
      searches = KeywordSearches<String>((token, limit) {
        queries++;
        final hits = [for (final p in people) if (searchKeywords(names: [p]).contains(token)) p];
        return Stream.value(hits.take(limit).toList());
      }, (name, query) => keywordsMatch(searchKeywords(names: [name]), query));
    });

    test('a longer word is answered from the shorter word’s complete results', () async {
      final ram = searches.search('ram', 10).listen((_) {});
      await settle();
      expect(await searches.search('rame', 10).first, ['Ramesh Kumar']);
      expect(await searches.search('ramya', 10).first, ['Ramya Iyer']);
      expect(queries, 1, reason: 'only "ram" asked the server');
      await ram.cancel();
    });

    test('results cut off by the limit are not reused: they may miss matches', () async {
      final ra = searches.search('ra', 2).listen((_) {}); // 3 match, only 2 delivered
      await settle();
      expect(await searches.search('rak', 2).first, ['Rakesh Jain']);
      expect(queries, 2);
      await ra.cancel();
    });

    test('every typed word must match', () async {
      final ram = searches.search('ram', 10).listen((_) {});
      await settle();
      expect(await searches.search('ram kumar', 10).first, ['Ramesh Kumar']);
      await ram.cancel();
    });

    test('a bill number is never answered from a shorter one', () async {
      final a = searches.search('inv-004', 10).listen((_) {});
      await settle();
      await searches.search('inv-0042', 10).first;
      expect(queries, 2);
      await a.cancel();
    });
  });

  group('Amounts due on the Customers list', () {
    const session = ShopSession(shopId: 'shopA', uid: 'owner1');

    test('only the listed customers’ bills are read, 30 customers per query', () async {
      final db = FakeFirebaseFirestore();
      final bills = FirestoreBillRepository(db, session);
      Bill bill(String customer, OrderStatus status, {double paid = 0}) => Bill(
        id: '',
        billNo: '',
        customerId: customer,
        customerName: customer,
        customerMobile: '',
        date: DateTime(2026, 12, 1),
        status: status,
        items: const [BillItem(name: 'Frame', rate: 1000)],
        payments: [if (paid > 0) Payment(amount: paid, date: DateTime(2026, 12, 1))],
      );
      await bills.save(bill('c1', OrderStatus.delivered, paid: 400)); // owes 600
      await bills.save(bill('c2', OrderStatus.ready)); // balance paid at pick-up: not owed
      await bills.save(bill('c35', OrderStatus.delivered)); // owes 1000, in the second chunk
      await bills.save(bill('c3', OrderStatus.delivered, paid: 1000)); // paid
      await settle();

      final ids = [for (var i = 1; i <= 40; i++) 'c$i'];
      final owed = <String, double>{};
      for (final b in await bills.watchDueFor(ids).first) {
        if (b.isDue) owed[b.customerId] = (owed[b.customerId] ?? 0) + b.balance;
      }
      expect(owed, {'c1': 600, 'c35': 1000});
    });
  });

  group('Home’s totals', () {
    test('are counted again after this phone changes a bill', () async {
      final db = MemoryDatabase();
      final c = ProviderContainer(overrides: [memoryDatabaseProvider.overrideWithValue(db)]);
      addTearDown(c.dispose);
      final sub = c.listen(billTotalsProvider, (_, _) {});
      addTearDown(sub.close);
      expect((await c.read(billTotalsProvider.future)).dueBills, 0);

      await MemoryBillRepository(db).save(Bill(
        id: '',
        billNo: '',
        customerId: 'c1',
        customerName: 'Asha',
        customerMobile: '',
        date: DateTime.now(),
        status: OrderStatus.delivered,
        items: const [BillItem(name: 'Frame', rate: 1500)],
      ));
      await Future<void>.delayed(const Duration(milliseconds: 700));
      final totals = await c.read(billTotalsProvider.future);
      expect(totals.dueBills, 1);
      expect(totals.pendingDues, 1500);
    });
  });

  group('Detail listeners', () {
    testWidgets('close a while after their screen does, not at once and not never', (t) async {
      final c = ProviderContainer(overrides: [memoryDatabaseProvider.overrideWithValue(MemoryDatabase())]);
      addTearDown(c.dispose);
      final sub = c.listen(customerProvider('c1'), (_, _) {});
      await t.pump();
      sub.close();
      await t.pump(const Duration(minutes: 1));
      expect(c.read(customerProvider('c1').exists), isTrue, reason: 'going back to it soon costs nothing');
      await t.pump(const Duration(minutes: 2));
      expect(c.read(customerProvider('c1').exists), isFalse, reason: 'its listener is closed');
    });

    test('a customer saved in the demo is found by its own listener', () async {
      final db = MemoryDatabase();
      final c = ProviderContainer(overrides: [memoryDatabaseProvider.overrideWithValue(db)]);
      addTearDown(c.dispose);
      final saved = await MemoryCustomerRepository(db)
          .save(Customer(id: '', name: 'Asha', mobile: '9000000001', createdAt: DateTime(2026)));
      final got = Completer<Customer?>();
      final sub = c.listen(customerProvider(saved.id), (_, next) {
        if (next.hasValue && !got.isCompleted) got.complete(next.value);
      }, fireImmediately: true);
      addTearDown(sub.close);
      expect((await got.future)?.name, 'Asha');
    });
  });
}
