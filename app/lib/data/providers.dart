import 'package:flutter_riverpod/flutter_riverpod.dart';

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
// ---------------------------------------------------------------------------

/// Customers by name, the first `limit`.
final customerPageProvider = StreamProvider.autoDispose.family<List<Customer>, int>(
  (ref, limit) => ref.watch(customerRepositoryProvider).watchPage(limit: limit),
);

final customerSearchProvider = StreamProvider.autoDispose.family<List<Customer>, String>(
  (ref, query) => ref.watch(customerRepositoryProvider).search(query),
);

final customerProvider = StreamProvider.family<Customer?, String>(
  (ref, id) => ref.watch(customerRepositoryProvider).watch(id),
);

/// Newest prescriptions, optionally within a date range.
typedef RxListQuery = ({int limit, DateTime? from, DateTime? to});

final recentPrescriptionsProvider = StreamProvider.autoDispose.family<List<Prescription>, RxListQuery>(
  (ref, q) => ref.watch(prescriptionRepositoryProvider).watchRecent(limit: q.limit, from: q.from, to: q.to),
);

final prescriptionSearchProvider = StreamProvider.autoDispose.family<List<Prescription>, String>(
  (ref, query) => ref.watch(prescriptionRepositoryProvider).search(query),
);

final customerPrescriptionsProvider = StreamProvider.family<List<Prescription>, String>(
  (ref, customerId) => ref.watch(prescriptionRepositoryProvider).watchForCustomer(customerId),
);

final prescriptionProvider = StreamProvider.family<Prescription?, String>(
  (ref, id) => ref.watch(prescriptionRepositoryProvider).watch(id),
);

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

final dueBillsProvider = StreamProvider<List<Bill>>((ref) => ref.watch(billRepositoryProvider).watchDue());

final openOrdersProvider = StreamProvider<List<Bill>>((ref) => ref.watch(billRepositoryProvider).watchOpenOrders());

/// Bills created today or paid today.
final todayActivityProvider = StreamProvider<List<Bill>>(
  (ref) => ref.watch(billRepositoryProvider).watchActivityOn(ref.watch(currentDayProvider)),
);

final customerBillsProvider = StreamProvider.family<List<Bill>, String>(
  (ref, customerId) => ref.watch(billRepositoryProvider).watchForCustomer(customerId),
);

final billProvider = StreamProvider.family<Bill?, String>((ref, id) => ref.watch(billRepositoryProvider).watch(id));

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
  });
  final double todaySales;
  final double todayCollection;
  final double pendingDues;
  final int dueBills;
  final int readyOrders;
  final int inProgressOrders;
  final int todayBills;
}

bool isSameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Pure calculation, shared by the provider and tests.
DashboardStats computeDashboardStats({
  required List<Bill> todayActivity,
  required List<Bill> due,
  required List<Bill> open,
  required DateTime now,
}) {
  final createdToday = todayActivity.where((b) => isSameDay(b.date, now)).toList();
  return DashboardStats(
    todaySales: createdToday.fold(0, (s, b) => s + b.total),
    todayBills: createdToday.length,
    todayCollection: todayActivity.fold(
      0,
      (s, b) => s + b.payments.where((p) => isSameDay(p.date, now)).fold(0.0, (t, p) => t + p.amount),
    ),
    pendingDues: due.fold(0, (s, b) => s + b.balance),
    dueBills: due.length,
    readyOrders: open.where((b) => b.status == OrderStatus.ready).length,
    inProgressOrders: open.where((b) => b.status == OrderStatus.ordered || b.status == OrderStatus.inLab).length,
  );
}

final dashboardStatsProvider = Provider<AsyncValue<DashboardStats>>((ref) {
  final today = ref.watch(todayActivityProvider);
  final due = ref.watch(dueBillsProvider);
  final open = ref.watch(openOrdersProvider);
  for (final v in [today, due, open]) {
    if (v.hasError) return AsyncValue.error(v.error!, v.stackTrace ?? StackTrace.current);
  }
  if (!today.hasValue || !due.hasValue || !open.hasValue) return const AsyncValue.loading();
  return AsyncValue.data(
    computeDashboardStats(todayActivity: today.value!, due: due.value!, open: open.value!, now: ref.watch(currentDayProvider)),
  );
});

extension _Let<T> on T {
  T let(void Function(T) f) {
    f(this);
    return this;
  }
}
