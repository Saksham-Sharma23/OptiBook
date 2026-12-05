// Renders key screens to PNG for visual review:
//   flutter test test/screenshots --update-goldens
// Output: test/screenshots/out/*.png (not part of the normal test run's assertions).
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/data/auth/auth_controller.dart';
import 'package:optibook/data/auth/auth_service.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';
import 'package:optibook/data/session.dart';

import 'package:optibook/data/scan/text_scanner.dart';
import 'package:optibook/widgets/scan_rx.dart';

import '../b5_scan_rx_test.dart' show FakePhotoStore, FakeScanner, slip;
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

const _owner = SignedIn(AuthUser(uid: 'u1', email: 'owner@drishti.in', name: 'Neha Sharma'),
    ShopSession(shopId: 's1', uid: 'u1'));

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
  testWidgets('new bill', (t) => shoot(t, '19_new_bill', '/bills/new'));
  testWidgets('number pad', (t) => shoot(t, '20_number_pad', '/prescriptions/new?customerId=c1', act: () async {
        await t.tap(find.bySemanticsLabel(RegExp(r'^Right SPH')));
        await t.pumpAndSettle();
        await t.tap(find.text('Number pad'));
        await t.pumpAndSettle();
        for (final k in ['1', '2', '5']) {
          await t.tap(find.text(k).last);
          await t.pump();
        }
      }));
  testWidgets('bills', (t) => shoot(t, '07_bills', '/bills'));
  testWidgets('bill detail', (t) => shoot(t, '08_bill_detail', '/bills/b2'));
  testWidgets('bill form', (t) => shoot(t, '09_bill_form', '/bills/b2/edit'));
  testWidgets('customer form', (t) => shoot(t, '10_customer_form', '/customers/new'));
  testWidgets('calculator', (t) => shoot(t, '11_calculator', '/calculator'));
  testWidgets('settings', (t) => shoot(t, '12_settings', '/settings'));
  testWidgets('menu', (t) => shoot(t, '21_menu', '/', stage: _owner, act: () async {
        await t.tap(find.byTooltip('Menu'));
      }));
  testWidgets('profile', (t) => shoot(t, '22_profile', '/profile', stage: _owner));
  testWidgets('about', (t) async {
    PackageInfo.setMockInitialValues(
        appName: 'OptiBook', packageName: 'com.optibook.optibook', version: '1.0.0', buildNumber: '1', buildSignature: '');
    await shoot(t, '23_about', '/about');
  });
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
  testWidgets('rx scanned', (t) async {
    final router = await pumpOptiBook(t, overrides: [
      textScannerProvider.overrideWithValue(FakeScanner(slip('''
        SPH     CYL     AXIS    ADD
RE     -2.00   -0.75    175    +1.50
LE     -2.25   -1.30     10    +1.50'''))),
      slipPhotoPickerProvider.overrideWithValue((_) async => '/camera/slip.jpg'),
      photoStoreProvider.overrideWithValue(FakePhotoStore()),
    ]);
    router.go('/prescriptions/new?customerId=c1');
    Future<void> frames(int n) async {
      for (var i = 0; i < n; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await frames(10);
    await t.ensureVisible(find.text('Scan prescription'));
    await t.tap(find.text('Scan prescription'));
    await frames(6);
    await t.tap(find.text('Take a photo'));
    await frames(20);
    await t.ensureVisible(find.text('Scan prescription'));
    await frames(5);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/19_rx_scanned.png'));
  });
  testWidgets('today dark', (t) => shoot(t, '13_today_dark', '/', dark: true));
  testWidgets('bill dark', (t) => shoot(t, '14_bill_dark', '/bills/b2', dark: true));
  testWidgets('rx list dark', (t) => shoot(t, '23_rx_list_dark', '/prescriptions', dark: true));
  testWidgets('rx list rows', (t) => shoot(t, '24_rx_list_rows', '/prescriptions', act: () async {
        await t.tap(find.byTooltip('List view'));
      }));
}

class _Dark extends ThemeModeNotifier {
  @override
  ThemeMode build() => ThemeMode.dark;
}
