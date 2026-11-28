// Renders key screens to PNG for visual review:
//   flutter test test/screenshots --update-goldens
// Output: test/screenshots/out/*.png (not part of the normal test run's assertions).
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/data/auth/auth_controller.dart';
import 'package:optibook/data/auth/auth_service.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';
import 'package:optibook/data/session.dart';

import '../support/test_app.dart';
import 'package:optibook/features/settings/settings_screen.dart' show themeModeProvider, ThemeModeNotifier;

Future<void> _loadFonts() async {
  final inter = FontLoader('Inter');
  for (final w in [400, 500, 600, 700]) {
    inter.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Inter-$w.ttf').readAsBytesSync())));
  }
  await inter.load();
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? 'D:/dev/flutter';
  final icons = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(
        File('$flutterRoot/bin/cache/artifacts/material_fonts/materialicons-regular.otf').readAsBytesSync())));
  await icons.load();
}

void main() {
  setUpAll(_loadFonts);

  Future<void> shoot(WidgetTester tester, String name, String route,
      {bool dark = false, AuthStage stage = const DemoMode(), MemoryDatabase? data, Future<void> Function()? act}) async {
    final router = await pumpOptiBook(
      tester,
      stage: stage,
      overrides: [
        if (dark) themeModeProvider.overrideWith(_Dark.new),
        if (data != null) memoryDatabaseProvider.overrideWithValue(data),
      ],
    );
    router.go(route);
    // Fixed frames instead of pumpAndSettle: cursors/spinners animate forever.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (act != null) {
      await act();
      await tester.pumpAndSettle();
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$name.png'));
  }

  testWidgets('today', (t) => shoot(t, '01_today', '/'));
  testWidgets('customers', (t) => shoot(t, '02_customers', '/customers'));
  testWidgets('customer', (t) => shoot(t, '03_customer', '/customers/c0'));
  testWidgets('rx list', (t) => shoot(t, '04_rx_list', '/prescriptions'));
  testWidgets('rx detail', (t) => shoot(t, '05_rx_detail', '/prescriptions/rx2'));
  testWidgets('rx form', (t) => shoot(t, '06_rx_form', '/prescriptions/new?customerId=c1'));
  testWidgets('bills', (t) => shoot(t, '07_bills', '/bills'));
  testWidgets('bill detail', (t) => shoot(t, '08_bill_detail', '/bills/b2'));
  testWidgets('bill form', (t) => shoot(t, '09_bill_form', '/bills/b2/edit'));
  testWidgets('customer form', (t) => shoot(t, '10_customer_form', '/customers/new'));
  testWidgets('calculator', (t) => shoot(t, '11_calculator', '/calculator'));
  testWidgets('settings', (t) => shoot(t, '12_settings', '/settings'));
  testWidgets('login', (t) => shoot(t, '15_login', '/', stage: const SignedOut()));
  testWidgets('shop setup', (t) => shoot(t, '16_shop_setup', '/',
      stage: const NeedsShop(AuthUser(uid: 'u1', email: 'owner@example.com', name: 'Owner'))));
  testWidgets('trash', (t) async {
    final db = MemoryDatabase();
    seedDemoData(db);
    await t.runAsync(() async {
      await MemoryCustomerRepository(db).delete('c0');
      await MemoryBillRepository(db).delete('b4');
    });
    await shoot(t, '17_trash', '/settings/trash', data: db);
  });
  testWidgets('delete shop', (t) => shoot(t, '18_delete_shop', '/settings/delete-shop',
      stage: const SignedIn(AuthUser(uid: 'u1', email: 'owner@example.com', name: 'Owner'),
          ShopSession(shopId: 's1', uid: 'u1'))));
  testWidgets('today dark', (t) => shoot(t, '13_today_dark', '/', dark: true));
  testWidgets('bill dark', (t) => shoot(t, '14_bill_dark', '/bills/b2', dark: true));
}

class _Dark extends ThemeModeNotifier {
  @override
  ThemeMode build() => ThemeMode.dark;
}
