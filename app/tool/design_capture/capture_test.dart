// Renders every screen and state of the current app for the design review.
// Output: <repo>/design-review/current-screens/*.png (git-ignored).
// Run from app/:  flutter test tool/design_capture/capture_test.dart --update-goldens
// Not part of the normal test run (it lives outside test/).
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/data/auth/auth_controller.dart';
import 'package:optibook/data/auth/auth_service.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';
import 'package:optibook/data/session.dart';
import 'package:optibook/data/sync_status.dart';
import 'package:optibook/features/lock/app_lock.dart';
import 'package:optibook/features/settings/settings_screen.dart' show themeModeProvider, ThemeModeNotifier;

import '../../test/support/test_app.dart';

const _out = '../../../design-review/current-screens';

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

class _Dark extends ThemeModeNotifier {
  @override
  ThemeMode build() => ThemeMode.dark;
}

class _Locked extends AppLockController {
  @override
  AppLockState build() => const AppLockState(enabled: true, locked: true);
}

const _owner = AuthUser(uid: 'u1', email: 'owner@example.com', name: 'Owner');

void main() {
  setUpAll(_loadFonts);
  tearDown(WriteTracker.instance.reset);

  Future<void> shot(
    WidgetTester t,
    String name,
    String route, {
    bool dark = false,
    AuthStage stage = const DemoMode(),
    bool empty = false,
    bool locked = false,
    Future<void> Function()? act,
  }) async {
    final router = await pumpOptiBook(t, stage: stage, overrides: [
      if (dark) themeModeProvider.overrideWith(_Dark.new),
      if (empty) memoryDatabaseProvider.overrideWithValue(MemoryDatabase()),
      if (locked) appLockProvider.overrideWith(_Locked.new),
    ]);
    router.go(route);
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    if (act != null) {
      await act();
      await t.pumpAndSettle();
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('$_out/$name.png'));
  }

  Future<void> tapText(WidgetTester t, String text) async {
    final f = find.text(text).last;
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> tapLabel(WidgetTester t, String prefix) async {
    await t.tap(find.bySemanticsLabel(RegExp('^$prefix')).first);
    await t.pumpAndSettle();
  }

  Future<void> type(WidgetTester t, Finder field, String text) async {
    await t.enterText(field, text);
    await t.pump(const Duration(milliseconds: 400)); // searches wait for typing to pause
    await t.pumpAndSettle();
  }

  // ------------------------------------------------------------ sign-in
  testWidgets('login', (t) => shot(t, '01_login', '/', stage: const SignedOut()));
  testWidgets('login email', (t) => shot(t, '02_login_email_sheet', '/',
      stage: const SignedOut(), act: () => tapText(t, 'Sign in with email')));
  testWidgets('login error', (t) => shot(t, '03_login_offline_error', '/',
      stage: const SignedOut(error: 'No internet connection. Connect once to finish signing in.')));
  testWidgets('verify email', (t) => shot(t, '04_verify_email', '/',
      stage: const NeedsVerification(AuthUser(uid: 'u2', email: 'new@shop.in', emailVerified: false))));
  testWidgets('shop setup', (t) => shot(t, '05_shop_setup', '/', stage: const NeedsShop(_owner)));
  testWidgets('lock', (t) => shot(t, '06_app_lock', '/', locked: true));

  // ------------------------------------------------------------ today
  testWidgets('today', (t) => shot(t, '10_today', '/'));
  testWidgets('today empty', (t) => shot(t, '11_today_empty', '/', empty: true));
  testWidgets('today sync', (t) => shot(t, '12_today_sync_waiting', '/', act: () async {
        WriteTracker.instance.track(Completer<void>().future, 'Bill INV-0009');
        await t.pump(const Duration(seconds: 3));
      }));
  testWidgets('today dark', (t) => shot(t, '13_today_dark', '/', dark: true));

  // ------------------------------------------------------------ customers
  testWidgets('customers', (t) => shot(t, '20_customers', '/customers'));
  testWidgets('customers search', (t) => shot(t, '21_customers_search', '/customers',
      act: () => type(t, find.byType(TextField).first, 'ra')));
  testWidgets('customers empty', (t) => shot(t, '22_customers_empty', '/customers', empty: true));
  testWidgets('customer profile', (t) => shot(t, '23_customer_profile', '/customers/c0'));
  testWidgets('customer form', (t) => shot(t, '24_customer_form', '/customers/new'));
  testWidgets('customer form errors', (t) => shot(t, '25_customer_form_errors', '/customers/new',
      act: () => tapText(t, 'Save customer')));
  testWidgets('discard dialog', (t) => shot(t, '26_discard_changes_dialog', '/customers', act: () async {
        await tapText(t, 'Add customer');
        await t.enterText(find.byType(TextFormField).first, 'Anita Rao');
        await t.pageBack();
      }));
  testWidgets('customers dark', (t) => shot(t, '27_customers_dark', '/customers', dark: true));

  // ------------------------------------------------------------ prescriptions
  testWidgets('rx list', (t) => shot(t, '30_rx_list', '/prescriptions'));
  testWidgets('rx list empty', (t) => shot(t, '31_rx_list_empty', '/prescriptions', empty: true));
  testWidgets('rx detail', (t) => shot(t, '32_rx_detail', '/prescriptions/rx2'));
  testWidgets('rx new blank', (t) => shot(t, '33_rx_new_blank', '/prescriptions/new'));
  testWidgets('rx new suggestions', (t) => shot(t, '34_rx_new_customer_suggestions', '/prescriptions/new',
      act: () => type(t, find.byType(TextField).first, 'Ram')));
  testWidgets('rx new linked', (t) => shot(t, '35_rx_new_linked_customer', '/prescriptions/new?customerId=c1'));
  testWidgets('power buttons', (t) => shot(t, '36_power_sheet_buttons', '/prescriptions/new?customerId=c1', act: () async {
        await tapLabel(t, 'Right SPH');
        await tapText(t, 'Buttons');
      }));
  testWidgets('power pad', (t) => shot(t, '37_power_sheet_number_pad', '/prescriptions/new?customerId=c1', act: () async {
        await tapLabel(t, 'Right SPH');
        await tapText(t, 'Number pad');
        for (final k in ['1', '2', '5']) {
          await t.tap(find.text(k).last);
          await t.pump();
        }
      }));
  testWidgets('axis sheet', (t) => shot(t, '38_axis_sheet', '/prescriptions/new?customerId=c1', act: () async {
        await tapLabel(t, 'Right CYL');
        await tapText(t, 'Buttons');
        await tapText(t, '-0.50');
        await tapLabel(t, 'Right axis');
      }));
  testWidgets('rx warnings', (t) => shot(t, '39_rx_check_values_dialog', '/prescriptions/new?customerId=c1', act: () async {
        await tapLabel(t, 'Right CYL');
        await tapText(t, 'Buttons');
        await tapText(t, '-0.50');
        await t.tap(find.text('Save prescription'));
        await t.pumpAndSettle();
      }));
  testWidgets('rx form dark', (t) => shot(t, '40_rx_new_dark', '/prescriptions/new?customerId=c1', dark: true));

  // ------------------------------------------------------------ bills
  testWidgets('bills', (t) => shot(t, '50_bills', '/bills'));
  testWidgets('bills dues', (t) => shot(t, '51_bills_filter_dues', '/bills', act: () => tapText(t, 'Dues')));
  testWidgets('bills empty', (t) => shot(t, '52_bills_empty', '/bills', empty: true));
  testWidgets('bill detail', (t) => shot(t, '53_bill_detail', '/bills/b2'));
  testWidgets('bill detail menu', (t) => shot(t, '54_bill_detail_menu', '/bills/b2', act: () async {
        await t.tap(find.byTooltip('More'));
        await t.pumpAndSettle();
      }));
  testWidgets('bill new blank', (t) => shot(t, '55_bill_new_blank', '/bills/new'));
  testWidgets('bill new suggestions', (t) => shot(t, '56_bill_new_customer_suggestions', '/bills/new',
      act: () => type(t, find.byType(TextField).first, 'Ram')));
  testWidgets('bill item sheet', (t) => shot(t, '57_bill_item_sheet', '/bills/new',
      act: () => tapText(t, 'Add frame, lens or service')));
  testWidgets('bill edit', (t) => shot(t, '58_bill_edit', '/bills/b2/edit'));
  testWidgets('payment sheet', (t) => shot(t, '59_payment_sheet', '/bills/b2/edit',
      act: () => tapText(t, 'Add another payment')));
  testWidgets('bill dark', (t) => shot(t, '60_bill_detail_dark', '/bills/b2', dark: true));

  // ------------------------------------------------------------ tools and settings
  testWidgets('calculator', (t) => shot(t, '70_calculator', '/calculator'));
  testWidgets('settings', (t) => shot(t, '71_settings', '/settings'));
  testWidgets('settings signed in', (t) => shot(t, '72_settings_signed_in', '/settings',
      stage: const SignedIn(_owner, ShopSession(shopId: 's1', uid: 'u1'))));
  testWidgets('shop profile', (t) => shot(t, '73_shop_details', '/settings/shop'));
  testWidgets('trash', (t) async {
    final db = MemoryDatabase();
    seedDemoData(db);
    await t.runAsync(() async {
      await MemoryCustomerRepository(db).delete('c0');
      await MemoryBillRepository(db).delete('b4');
    });
    final router = await pumpOptiBook(t, overrides: [memoryDatabaseProvider.overrideWithValue(db)]);
    router.go('/settings/trash');
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('$_out/74_trash.png'));
  });
  testWidgets('delete shop', (t) => shot(t, '75_delete_shop', '/settings/delete-shop',
      stage: const SignedIn(_owner, ShopSession(shopId: 's1', uid: 'u1'))));
}
