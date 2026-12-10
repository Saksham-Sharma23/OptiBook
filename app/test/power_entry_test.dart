import 'package:flutter_test/flutter_test.dart';

import 'support/test_app.dart';

// T-003: picking a power with a big Minus / Plus choice and no scrolling.
void main() {
  Future<void> openRxForm(WidgetTester tester) async {
    final router = await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    router.push('/prescriptions/new?customerId=c1');
    await tester.pumpAndSettle();
  }

  /// Opens a box of the power grid on the Buttons picker.
  Future<void> open(WidgetTester tester, String box) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^$box')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buttons'));
    await tester.pumpAndSettle();
  }

  Future<void> tapLabel(WidgetTester tester, String label) async {
    await tester.tap(find.bySemanticsLabel(label));
    await tester.pumpAndSettle();
  }

  Finder selected(String label) => find.bySemanticsLabel(label).hitTestable();

  testWidgets('an empty SPH box starts on Minus and any 0–6 power is one tap, no scrolling', (tester) async {
    await openRxForm(tester);
    await open(tester, 'Right SPH');
    expect(tester.getSemantics(find.bySemanticsLabel('Minus')), isSemantics(isSelected: true));
    expect(tester.getSemantics(find.bySemanticsLabel('Plus')), isSemantics(isSelected: false));
    for (final v in ['0.00', '-0.25', '-3.50', '-6.75']) {
      expect(selected(v), findsOneWidget, reason: '$v is on screen without scrolling');
    }
    expect(find.bySemanticsLabel('+1.00'), findsNothing, reason: 'only minus values while Minus is chosen');

    await tapLabel(tester, '-2.75');
    expect(find.text('-2.75'), findsOneWidget, reason: 'the value lands in the grid');
  });

  testWidgets('Plus shows the plus values, and the other eye starts on the same sign', (tester) async {
    await openRxForm(tester);
    await open(tester, 'Right SPH');
    await tapLabel(tester, 'Plus');
    expect(tester.getSemantics(find.bySemanticsLabel('Plus')), isSemantics(isSelected: true));
    await tapLabel(tester, '+1.50');
    expect(find.text('+1.50'), findsOneWidget);

    await open(tester, 'Left SPH');
    expect(tester.getSemantics(find.bySemanticsLabel('Plus')), isSemantics(isSelected: true));
    await tapLabel(tester, '+1.25');
    expect(find.text('+1.25'), findsOneWidget);
  });

  testWidgets('strong powers are in the 7–13 and 14–20 tabs, and a box reopens on its own tab', (tester) async {
    await openRxForm(tester);
    await open(tester, 'Right SPH');
    expect(find.text('0–6'), findsOneWidget);
    await tester.tap(find.text('7–13'));
    await tester.pumpAndSettle();
    await tapLabel(tester, '-8.50');
    expect(find.text('-8.50'), findsOneWidget);

    await open(tester, 'Right SPH');
    expect(selected('-8.50'), findsOneWidget, reason: 'opens on the 7–13 tab with the value');
    await tester.tap(find.text('14–20'));
    await tester.pumpAndSettle();
    expect(selected('-20.00'), findsOneWidget);
    expect(find.bySemanticsLabel('-20.25'), findsNothing);
    await tester.tapAt(const Offset(20, 20)); // close without picking
    await tester.pumpAndSettle();
    expect(find.text('-8.50'), findsOneWidget, reason: 'closing without a pick keeps the value');

    await open(tester, 'Left SPH');
    expect(selected('-8.50'), findsOneWidget, reason: 'the other eye opens on the same tab');
  });

  testWidgets('CYL fits on one screen without tabs', (tester) async {
    await openRxForm(tester);
    await open(tester, 'Right CYL');
    expect(find.text('0–6'), findsNothing);
    expect(selected('0.00'), findsOneWidget);
    expect(selected('-6.00'), findsOneWidget);
    expect(find.bySemanticsLabel('-6.25'), findsNothing);
    await tapLabel(tester, '-0.75');
    expect(find.text('-0.75'), findsOneWidget);
  });

  testWidgets('ADD has no sign to choose', (tester) async {
    await openRxForm(tester);
    await open(tester, 'Right ADD');
    expect(find.bySemanticsLabel('Minus'), findsNothing);
    expect(find.bySemanticsLabel('Plus'), findsNothing);
    expect(selected('+0.75'), findsOneWidget);
    expect(selected('+3.50'), findsOneWidget);
    await tapLabel(tester, '+2.25');
    expect(find.text('+2.25'), findsOneWidget);
  });

  testWidgets('the number pad also starts on the other eye’s sign', (tester) async {
    await openRxForm(tester);
    await open(tester, 'Right SPH');
    await tapLabel(tester, 'Plus');
    await tapLabel(tester, '+1.50');

    await tester.tap(find.bySemanticsLabel(RegExp('^Left SPH')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Number pad'));
    await tester.pumpAndSettle();
    for (final k in ['1', '2', '5']) {
      await tester.tap(find.text(k).last);
      await tester.pump();
    }
    expect(find.text('= +1.25'), findsOneWidget);
    await tester.tap(find.text('Buttons'));
    await tester.pumpAndSettle();
  });
}
