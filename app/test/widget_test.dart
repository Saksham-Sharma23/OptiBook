import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/data/auth/auth_controller.dart';
import 'package:optibook/data/auth/auth_service.dart';

import 'support/test_app.dart';

void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    await pumpOptiBook(tester);
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester, String label) async {
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
    await tester.pumpAndSettle();
  }

  testWidgets('Today shows shop name and the attention list', (tester) async {
    await pumpApp(tester);
    expect(find.text('Drishti Opticals'), findsWidgets);
    expect(find.text("Today's sales"), findsOneWidget);
    expect(find.text('Ready to collect'), findsOneWidget);
    expect(find.textContaining('Dues · '), findsOneWidget);
    expect(find.text('In progress'), findsOneWidget);
    expect(find.byTooltip('New order'), findsOneWidget);
  });

  testWidgets('Tabs open customers, orders and bills', (tester) async {
    await pumpApp(tester);

    await tab(tester, 'Customers');
    expect(find.text('Ramesh Kumar'), findsOneWidget);

    await tab(tester, 'Orders');
    expect(find.byTooltip('New order'), findsOneWidget);

    await tab(tester, 'Bills');
    expect(find.text('Bill Book'), findsWidgets);
  });

  testWidgets('Customer profile shows prescriptions and dues', (tester) async {
    await pumpApp(tester);
    await tab(tester, 'Customers');
    await tester.tap(find.text('Ramesh Kumar'));
    await tester.pumpAndSettle();
    expect(find.text('Balance due'), findsOneWidget);
    expect(find.text('RX-0002'), findsOneWidget);
  });

  testWidgets('Signed-out users land on the login screen', (tester) async {
    await pumpOptiBook(tester, stage: const SignedOut());
    await tester.pumpAndSettle();
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Explore with sample data'), findsOneWidget);
  });

  testWidgets('A new account is sent to shop setup', (tester) async {
    await pumpOptiBook(tester, stage: const NeedsShop(AuthUser(uid: 'u1', email: 'owner@example.com')));
    await tester.pumpAndSettle();
    expect(find.text('Set up your shop'), findsWidgets);
    expect(find.textContaining('owner@example.com'), findsOneWidget);
  });

  testWidgets('Dark theme renders', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await pumpApp(tester);
    expect(find.text("Today's sales"), findsOneWidget);
  });
}
