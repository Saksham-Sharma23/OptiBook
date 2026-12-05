// H7: "Today" must move on at midnight even if the app is never closed.
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/current_day.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';

void main() {
  tearDown(() => CurrentDay.clock = DateTime.now);

  /// Runs the fake clock from [start]; it advances as the test pumps.
  void clockFrom(WidgetTester t, DateTime start) {
    final shift = start.difference(t.binding.clock.now());
    CurrentDay.clock = () => t.binding.clock.now().add(shift);
  }

  /// Lets the in-memory streams deliver.
  Future<void> frames(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 10));
    }
  }

  testWidgets('moves to the next day at midnight', (t) async {
    clockFrom(t, DateTime(2026, 11, 28, 23, 59));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(currentDayProvider), DateTime(2026, 11, 28));

    await t.pump(const Duration(seconds: 30));
    expect(container.read(currentDayProvider), DateTime(2026, 11, 28));

    await t.pump(const Duration(seconds: 32)); // 00:00:02
    expect(container.read(currentDayProvider), DateTime(2026, 11, 29));

    // And again the night after.
    await t.pump(const Duration(hours: 24));
    expect(container.read(currentDayProvider), DateTime(2026, 11, 30));
  });

  testWidgets('catches up when the app comes back after the phone slept', (t) async {
    var now = DateTime(2026, 11, 28, 18);
    CurrentDay.clock = () => now;
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(currentDayProvider), DateTime(2026, 11, 28));

    now = DateTime(2026, 11, 29, 9); // the timer never fired while asleep
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(container.read(currentDayProvider), DateTime(2026, 11, 29));
  });

  testWidgets("today's sales start again from zero the next morning", (t) async {
    clockFrom(t, DateTime(2026, 11, 28, 23, 59));
    final db = MemoryDatabase();
    final container = ProviderContainer(overrides: [memoryDatabaseProvider.overrideWithValue(db)]);
    addTearDown(container.dispose);
    final sub = container.listen(dashboardStatsProvider, (_, _) {});
    addTearDown(sub.close);

    await MemoryBillRepository(db).save(
      Bill(
        id: '',
        billNo: '',
        customerId: 'c1',
        customerName: 'Asha',
        customerMobile: '',
        date: DateTime(2026, 11, 28, 23, 30),
        items: const [BillItem(name: 'Frame', rate: 1200)],
      ),
    );
    await frames(t);
    expect(container.read(dashboardStatsProvider).value?.todaySales, 1200);

    await t.pump(const Duration(minutes: 2));
    await frames(t);
    expect(container.read(dashboardStatsProvider).value?.todaySales, 0);
  });
}
