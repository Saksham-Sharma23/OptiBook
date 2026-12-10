import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show TextField;
import 'package:optibook/widgets/power_grid.dart' show mirrorAxis;

import 'support/test_app.dart';

// T-005: the AXIS picker: one tap in 5° steps, a TABO picture, and the other
// eye's axis as Same / Mirror. Typing stays as the Type tab.
void main() {
  test('the mirror of an axis is 180 minus it; 90 and 180 mirror to themselves', () {
    expect(mirrorAxis(175), 5);
    expect(mirrorAxis(10), 170);
    expect(mirrorAxis(1), 179);
    expect(mirrorAxis(90), 90);
    expect(mirrorAxis(180), 180);
  });

  Future<void> openRxForm(WidgetTester tester) async {
    final router = await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    router.push('/prescriptions/new?customerId=c1');
    await tester.pumpAndSettle();
  }

  Future<void> tapLabel(WidgetTester tester, String label) async {
    await tester.tap(find.bySemanticsLabel(label));
    await tester.pumpAndSettle();
  }

  /// Gives [eye] a cylinder, so its AXIS box can be used.
  Future<void> setCyl(WidgetTester tester, String eye, String value) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^$eye CYL')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buttons'));
    await tester.pumpAndSettle();
    await tapLabel(tester, value);
  }

  /// Opens [eye]'s AXIS box on the Buttons tab.
  Future<void> openAxis(WidgetTester tester, String eye) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^$eye axis')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buttons'));
    await tester.pumpAndSettle();
  }

  testWidgets('one tap picks a multiple of 10, with no keyboard', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    expect(find.byType(TextField), findsNothing, reason: 'Buttons needs no keyboard');
    expect(find.bySemanticsLabel('No axis yet'), findsOneWidget);
    for (final a in ['10°', '90°', '180°']) {
      expect(find.bySemanticsLabel(a).hitTestable(), findsOneWidget);
    }
    await tapLabel(tester, '180°');
    expect(find.text('180°'), findsOneWidget, reason: 'the axis lands in the grid');
  });

  testWidgets('Ends in ·5 shows 5…175, and a box ending in 5 reopens there with its picture', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    await tester.tap(find.text('Ends in ·5'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('180°'), findsNothing);
    expect(find.bySemanticsLabel('5°').hitTestable(), findsOneWidget);
    await tapLabel(tester, '175°');
    expect(find.text('175°'), findsOneWidget);

    await openAxis(tester, 'Right');
    expect(find.bySemanticsLabel('175°').hitTestable(), findsOneWidget, reason: 'opens on ·5');
    expect(find.bySemanticsLabel('Axis 175° on the TABO scale'), findsOneWidget);
  });

  testWidgets('the other eye’s axis is one tap away, as Same or Mirror', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    await tester.tap(find.text('Ends in ·5'));
    await tester.pumpAndSettle();
    await tapLabel(tester, '175°');

    await setCyl(tester, 'Left', '-0.50');
    await openAxis(tester, 'Left');
    expect(find.text('Right eye is 175°'), findsOneWidget);
    expect(find.bySemanticsLabel('Same 175°'), findsOneWidget);
    await tapLabel(tester, 'Mirror 5°');
    expect(find.text('5°'), findsOneWidget, reason: 'left eye mirrored to 5°');
    expect(find.text('175°'), findsOneWidget, reason: 'right eye unchanged');
  });

  testWidgets('90 and 180 mirror to themselves, so only Same is offered', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    await tapLabel(tester, '180°');
    await setCyl(tester, 'Left', '-0.50');
    await openAxis(tester, 'Left');
    expect(find.bySemanticsLabel('Same 180°'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Mirror')), findsNothing);
  });

  testWidgets('Type is today’s entry, for any value like 87°', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await tester.tap(find.bySemanticsLabel(RegExp('^Right axis')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Type'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '87');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('87°'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel(RegExp('^Right axis')));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget, reason: 'the Type tab is remembered');
    await tester.tap(find.text('Buttons'));
    await tester.pumpAndSettle();
  });
}
