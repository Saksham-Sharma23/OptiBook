import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:optibook/data/models/customer.dart';
import 'package:optibook/data/models/prescription.dart';
import 'package:optibook/data/models/shop.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';

import 'support/test_app.dart';

/// One-off reads that take as long as a slow network: a form that waited for
/// them would show its spinner.
const _slow = Duration(milliseconds: 300);

class _SlowBills extends MemoryBillRepository {
  _SlowBills(super.db);
  @override
  Future<Bill?> get(String id) => Future.delayed(_slow, () => super.get(id));
}

class _SlowCustomers extends MemoryCustomerRepository {
  _SlowCustomers(super.db);
  @override
  Future<Customer?> get(String id) => Future.delayed(_slow, () => super.get(id));
}

class _SlowRxs extends MemoryPrescriptionRepository {
  _SlowRxs(super.db);
  @override
  Future<Prescription?> get(String id) => Future.delayed(_slow, () => super.get(id));
}

class _SlowSettings extends MemorySettingsRepository {
  _SlowSettings(super.db);
  @override
  Future<ShopSettings> get() => Future.delayed(_slow, () => super.get());
}

final _slowReads = [
  billRepositoryProvider.overrideWith((ref) => _SlowBills(ref.watch(memoryDatabaseProvider))),
  customerRepositoryProvider.overrideWith((ref) => _SlowCustomers(ref.watch(memoryDatabaseProvider))),
  prescriptionRepositoryProvider.overrideWith((ref) => _SlowRxs(ref.watch(memoryDatabaseProvider))),
  settingsRepositoryProvider.overrideWith((ref) => _SlowSettings(ref.watch(memoryDatabaseProvider))),
];

// Forms opened from a record's page fill from what that page already has
// loaded, so their first frame is the form itself, not a spinner.
void main() {
  /// Opens [detail], then [edit] from it, one frame at a time until [ready] shows.
  /// Fails if any of those frames shows a loading spinner. Paths may use the
  /// demo data, e.g. to find a prescription's id.
  Future<void> openThenEdit(
    WidgetTester tester,
    String Function(ProviderContainer) detail,
    String Function(ProviderContainer) edit,
    Finder ready,
  ) async {
    final router = await pumpOptiBook(tester, overrides: _slowReads);
    await tester.pumpAndSettle();
    final c = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    router.push(detail(c));
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'the page underneath has loaded');
    router.push(edit(c));
    for (var frame = 0; frame < 20 && ready.evaluate().isEmpty; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'frame $frame shows a spinner');
    }
    expect(ready, findsOneWidget);
    await tester.pumpAndSettle();
  }

  testWidgets('editing an order', (tester) async {
    await openThenEdit(tester, (_) => '/bills/b3', (_) => '/bills/b3/edit', find.text('Save order'));
    expect(find.textContaining('Edit order'), findsOneWidget);
  });

  testWidgets('a new order for the customer whose profile is open', (tester) async {
    await openThenEdit(tester, (_) => '/customers/c4', (_) => '/bills/new?customerId=c4', find.text('Save order'));
    expect(find.text('Change'), findsWidgets, reason: 'the customer is already linked');
  });

  testWidgets('editing a customer', (tester) async {
    await openThenEdit(tester, (_) => '/customers/c4', (_) => '/customers/c4/edit', find.text('Save changes'));
  });

  testWidgets('editing a prescription', (tester) async {
    String rx(ProviderContainer c) => c.read(memoryDatabaseProvider).bills['b3']!.prescriptionId!;
    await openThenEdit(tester, (c) => '/prescriptions/${rx(c)}', (c) => '/prescriptions/${rx(c)}/edit',
        find.text('Save prescription'));
    expect(find.textContaining('Edit '), findsWidgets);
  });
}
