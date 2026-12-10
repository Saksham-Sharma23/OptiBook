import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderBase;

import 'current_day.dart';
import 'models/bill.dart';
import 'models/customer.dart';
import 'models/prescription.dart';
import 'models/shop.dart';
import 'models/trash.dart';
import 'repositories/firestore_repositories.dart';
import 'repositories/local_photo_store.dart';
import 'repositories/memory_repositories.dart';
import 'repositories/repositories.dart';
import 'session.dart';

// ---------------------------------------------------------------------------
// Backend wiring. This is the ONLY place that decides which backend is used:
//   * no shop session  → in-memory demo data
//   * shop session set → Cloud Firestore, scoped to that shop
// The session is set by the login flow (phase B2).
// ---------------------------------------------------------------------------

final memoryDatabaseProvider = Provider<MemoryDatabase>((ref) => MemoryDatabase()..let(seedDemoData));

/// True while the app shows demo data (nobody signed in to a shop).
final isDemoProvider = Provider<bool>((ref) => ref.watch(sessionProvider) == null);

final customerRepositoryProvider = Provider<CustomerRepository>((ref) {
  final s = ref.watch(sessionProvider);
  return s == null
      ? MemoryCustomerRepository(ref.watch(memoryDatabaseProvider))
      : FirestoreCustomerRepository(ref.watch(firestoreProvider), s);
});

final prescriptionRepositoryProvider = Provider<PrescriptionRepository>((ref) {
  final s = ref.watch(sessionProvider);
  return s == null
      ? MemoryPrescriptionRepository(ref.watch(memoryDatabaseProvider))
      : FirestorePrescriptionRepository(ref.watch(firestoreProvider), s);
});

final billRepositoryProvider = Provider<BillRepository>((ref) {
  final s = ref.watch(sessionProvider);
  return s == null
      ? MemoryBillRepository(ref.watch(memoryDatabaseProvider))
      : FirestoreBillRepository(ref.watch(firestoreProvider), s);
});

final trashRepositoryProvider = Provider<TrashRepository>((ref) {
  final s = ref.watch(sessionProvider);
  return s == null
      ? MemoryTrashRepository(ref.watch(memoryDatabaseProvider))
      : FirestoreTrashRepository(ref.watch(firestoreProvider), s);
});

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  final s = ref.watch(sessionProvider);
  return s == null
      ? MemorySettingsRepository(ref.watch(memoryDatabaseProvider))
      : FirestoreSettingsRepository(ref.watch(firestoreProvider), s);
});

/// Local files for now; the owner's Google Drive in phase B3.
final photoStoreProvider = Provider<PhotoStore>((ref) => LocalPhotoStore());

// ---------------------------------------------------------------------------
// Read models used by the screens. Each is a targeted query. Lists are paged:
// the argument is how many records to load ("Show more" asks for another page).
//
// Each is a live Firestore listener, charged for every record it delivers when it
// starts. Those for one record or one customer close when their screen does (after
// [_kKeepOpen], so going back and forth doesn't start them again).
// ---------------------------------------------------------------------------

/// How long a detail screen's listeners stay open after it closes.
const _kKeepOpen = Duration(minutes: 2);

/// Keeps an autoDispose provider for [_kKeepOpen] after its last watcher leaves.
void _keepOpenAWhile(Ref ref) {
  final link = ref.keepAlive();
  Timer? timer;
  ref.onCancel(() => timer = Timer(_kKeepOpen, link.close));
  ref.onResume(() => timer?.cancel());
  ref.onDispose(() => timer?.cancel());
}

/// Customers by name, the first `limit`.
final customerPageProvider = StreamProvider.autoDispose.family<List<Customer>, int>(
  (ref, limit) => ref.watch(customerRepositoryProvider).watchPage(limit: limit),
);

final customerSearchProvider = StreamProvider.autoDispose.family<List<Customer>, String>(
  (ref, query) => ref.watch(customerRepositoryProvider).search(query),
);

/// Saved customers matching what's typed on an order or prescription form. Only a
/// few are shown, so only a few are read.
final customerSuggestionsProvider = StreamProvider.autoDispose.family<List<Customer>, String>(
  (ref, query) => ref.watch(customerRepositoryProvider).search(query, limit: 10),
);

final customerProvider = StreamProvider.autoDispose.family<Customer?, String>((ref, id) {
  _keepOpenAWhile(ref);
  return ref.watch(customerRepositoryProvider).watch(id);
});

/// Newest prescriptions, optionally within a date range.
typedef RxListQuery = ({int limit, DateTime? from, DateTime? to});

final recentPrescriptionsProvider = StreamProvider.autoDispose.family<List<Prescription>, RxListQuery>(
  (ref, q) => ref.watch(prescriptionRepositoryProvider).watchRecent(limit: q.limit, from: q.from, to: q.to),
);

final prescriptionSearchProvider = StreamProvider.autoDispose.family<List<Prescription>, String>(
  (ref, query) => ref.watch(prescriptionRepositoryProvider).search(query),
);

final customerPrescriptionsProvider = StreamProvider.autoDispose.family<List<Prescription>, String>((ref, customerId) {
  _keepOpenAWhile(ref);
  return ref.watch(prescriptionRepositoryProvider).watchForCustomer(customerId);
});

final prescriptionProvider = StreamProvider.autoDispose.family<Prescription?, String>((ref, id) {
  _keepOpenAWhile(ref);
  return ref.watch(prescriptionRepositoryProvider).watch(id);
});

/// Newest bills, optionally only those with one status.
typedef BillListQuery = ({int limit, OrderStatus? status});

final recentBillsProvider = StreamProvider.autoDispose.family<List<Bill>, BillListQuery>(
  (ref, q) => ref.watch(billRepositoryProvider).watchRecent(limit: q.limit, status: q.status),
);

final billSearchProvider = StreamProvider.autoDispose.family<List<Bill>, String>(
  (ref, query) => ref.watch(billRepositoryProvider).search(query),
);

/// The few bills shown on the Home screen.
final latestBillsProvider = StreamProvider<List<Bill>>(
  (ref) => ref.watch(billRepositoryProvider).watchRecent(limit: 5),
);

/// Bills owed (delivered, not fully paid), newest first: the first `limit`.
final dueBillsProvider = StreamProvider.autoDispose.family<List<Bill>, int>(
  (ref, limit) => ref.watch(billRepositoryProvider).watchDue(limit: limit),
);

/// What each of these customers owes (delivered bills not fully paid), for the
/// Customers list. The argument is up to [kDueChunk] customer ids joined by commas,
/// so a longer list adds a query instead of starting the earlier ones again.
final customerDuesProvider = StreamProvider.autoDispose.family<Map<String, double>, String>(
  (ref, ids) => ref.watch(billRepositoryProvider).watchDueFor(ids.split(',')).map((bills) {
    final dues = <String, double>{};
    for (final b in bills) {
      if (b.isDue) dues[b.customerId] = (dues[b.customerId] ?? 0) + b.balance;
    }
    return dues;
  }),
);

/// What [ids] owe, read [kDueChunk] customers per query (see [customerDuesProvider]).
Map<String, double> watchCustomerDues(WidgetRef ref, List<String> ids) {
  final out = <String, double>{};
  for (var i = 0; i < ids.length; i += kDueChunk) {
    final chunk = ids.sublist(i, i + kDueChunk > ids.length ? ids.length : i + kDueChunk).join(',');
    out.addAll(ref.watch(customerDuesProvider(chunk)).value ?? const {});
  }
  return out;
}

final openOrdersProvider = StreamProvider<List<Bill>>((ref) => ref.watch(billRepositoryProvider).watchOpenOrders());

/// Bills created today or paid today.
final todayActivityProvider = StreamProvider<List<Bill>>(
  (ref) => ref.watch(billRepositoryProvider).watchActivityOn(ref.watch(currentDayProvider)),
);

final customerBillsProvider = StreamProvider.autoDispose.family<List<Bill>, String>((ref, customerId) {
  _keepOpenAWhile(ref);
  return ref.watch(billRepositoryProvider).watchForCustomer(customerId);
});

final billProvider = StreamProvider.autoDispose.family<Bill?, String>((ref, id) {
  _keepOpenAWhile(ref);
  return ref.watch(billRepositoryProvider).watch(id);
});

/// Money owed and orders ready / in progress, counted by the server (see
/// [BillRepository.totals]): a few reads, instead of a listener on every open or
/// unpaid bill. Counted again after this phone changes a bill, when the app comes
/// back after a while (other phones' changes), and on pull-to-refresh on Home.
final billTotalsProvider = FutureProvider<BillTotals>((ref) async {
  final repo = ref.watch(billRepositoryProvider);
  final countedAt = DateTime.now();
  Timer? soon;
  final sub = repo.changes.listen((_) {
    // A delivery or a payment can be a few writes: count once, after them.
    soon?.cancel();
    soon = Timer(const Duration(milliseconds: 600), ref.invalidateSelf);
  });
  AppLifecycleListener? lifecycle;
  try {
    lifecycle = AppLifecycleListener(
      onResume: () {
        if (DateTime.now().difference(countedAt) > const Duration(minutes: 1)) ref.invalidateSelf();
      },
    );
  } catch (_) {
    // No Flutter binding (plain unit tests).
  }
  ref.onDispose(() {
    sub.cancel();
    soon?.cancel();
    lifecycle?.dispose();
  });
  return repo.totals();
});

final trashProvider = StreamProvider.autoDispose<List<TrashEntry>>((ref) => ref.watch(trashRepositoryProvider).watch());

final settingsProvider = StreamProvider<ShopSettings>((ref) => ref.watch(settingsRepositoryProvider).watch());

/// Record counts for Settings. Refreshed each time the screen opens.
final recordCountsProvider = FutureProvider.autoDispose<({int? customers, int? prescriptions, int? bills})>((
  ref,
) async {
  final customers = await ref.watch(customerRepositoryProvider).count();
  final rx = await ref.watch(prescriptionRepositoryProvider).count();
  final bills = await ref.watch(billRepositoryProvider).count();
  return (customers: customers, prescriptions: rx, bills: bills);
});

/// Figures for the dashboard, derived from targeted queries.
class DashboardStats {
  const DashboardStats({
    required this.todaySales,
    required this.todayCollection,
    required this.pendingDues,
    required this.dueBills,
    required this.readyOrders,
    required this.inProgressOrders,
    required this.todayBills,
    this.todayBalance = 0,
  });
  final double todaySales;

  /// What today's orders still owe (paid on pick-up or later).
  final double todayBalance;
  final double todayCollection;
  final double pendingDues;
  final int dueBills;
  final int readyOrders;
  final int inProgressOrders;
  final int todayBills;
}

bool isSameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Pure calculation, shared by the provider and tests: today's figures from the bills
/// active today, the rest from the counted [totals].
DashboardStats computeDashboardStats({
  required List<Bill> todayActivity,
  required BillTotals totals,
  required DateTime now,
}) {
  final createdToday = todayActivity.where((b) => isSameDay(b.date, now)).toList();
  return DashboardStats(
    todaySales: createdToday.fold(0, (s, b) => s + b.total),
    todayBills: createdToday.length,
    todayBalance: createdToday.fold(0, (s, b) => s + (b.hasDue ? b.balance : 0)),
    todayCollection: todayActivity.fold(
      0,
      (s, b) => s + b.payments.where((p) => isSameDay(p.date, now)).fold(0.0, (t, p) => t + p.amount),
    ),
    pendingDues: totals.pendingDues,
    dueBills: totals.dueBills,
    readyOrders: totals.readyOrders,
    inProgressOrders: totals.inProgressOrders,
  );
}

final dashboardStatsProvider = Provider<AsyncValue<DashboardStats>>((ref) {
  final today = ref.watch(todayActivityProvider);
  final totals = ref.watch(billTotalsProvider);
  // A failed recount keeps showing the last figures.
  if (today.hasError && !today.hasValue) return AsyncValue.error(today.error!, today.stackTrace ?? StackTrace.current);
  if (totals.hasError && !totals.hasValue) return AsyncValue.error(totals.error!, totals.stackTrace ?? StackTrace.current);
  if (!today.hasValue || !totals.hasValue) return const AsyncValue.loading();
  return AsyncValue.data(
    computeDashboardStats(todayActivity: today.value!, totals: totals.value!, now: ref.watch(currentDayProvider)),
  );
});

/// Reading what the app has already loaded, for screens that open instantly.
extension LoadedValue on WidgetRef {
  /// The value [provider] holds right now, or null if it hasn't loaded or nothing
  /// is using it. Never starts the provider (and so never opens a new listener):
  /// the screen a form is opened from usually keeps its record live, and that
  /// copy is both current and free.
  T? loaded<T>(ProviderBase<AsyncValue<T>> provider) => read(provider.exists) ? read(provider).value : null;
}

extension _Let<T> on T {
  T let(void Function(T) f) {
    f(this);
    return this;
  }
}
