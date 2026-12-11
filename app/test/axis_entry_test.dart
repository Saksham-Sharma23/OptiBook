import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show TextField;
import 'package:optibook/widgets/power_grid.dart' show mirrorAxis;

import 'support/test_app.dart';

// T-005: the AXIS picker on one screen: a protractor dial (any degree), −5 −1 +1 +5,
// typing in the same box, quick picks (every 5°, the other eye's axis as Same /
// Mirror) that set the dial, and "Use", the only thing that closes the sheet.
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

  Future<void> openAxis(WidgetTester tester, String eye) async {
    await tester.tap(find.bySemanticsLabel(RegExp('^$eye axis')));
    await tester.pumpAndSettle();
  }

  Finder dial() => find.bySemanticsLabel(RegExp('^Axis dial'));

  /// The point on the dial at [degrees], [fromCentre] pixels out (the centre is
  /// 22 px above the dial's bottom edge, midway across).
  Offset onDial(WidgetTester tester, double degrees, [double fromCentre = 100]) {
    final r = tester.getRect(dial());
    final centre = Offset(r.center.dx, r.bottom - 22);
    final a = degrees * math.pi / 180;
    return centre + Offset(math.cos(a), -math.sin(a)) * fromCentre;
  }

  String readout(WidgetTester tester) => tester.widget<TextField>(find.byType(TextField)).controller!.text;

  testWidgets('the dial follows the finger: top is 90°, the left edge 180°, and any degree in between',
      (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    expect(tester.testTextInput.isVisible, isFalse, reason: 'no keyboard until the number is tapped');
    expect(find.bySemanticsLabel('Axis dial, no axis yet'), findsOneWidget);

    await tester.tapAt(onDial(tester, 90));
    await tester.pumpAndSettle();
    expect(readout(tester), '90');
    await tester.tapAt(onDial(tester, 180, 150));
    await tester.pumpAndSettle();
    expect(readout(tester), '180');
    await tester.tapAt(onDial(tester, 87));
    await tester.pumpAndSettle();
    expect(readout(tester), '87');
    expect(find.bySemanticsLabel('Axis dial, 87°'), findsOneWidget);

    await tester.tap(find.text('Use 87°'));
    await tester.pumpAndSettle();
    expect(find.text('87°'), findsOneWidget, reason: 'the axis lands in the grid');
  });

  testWidgets('past either end of the dial it stays at 180°, never jumps to the other side', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    final r = tester.getRect(dial());
    final centre = Offset(r.center.dx, r.bottom - 22);
    await tester.tapAt(centre + const Offset(120, 12)); // below the base line, right side
    await tester.pumpAndSettle();
    expect(readout(tester), '180');
    await tester.tapAt(centre + const Offset(-120, 12)); // below, left side
    await tester.pumpAndSettle();
    expect(readout(tester), '180');
    await tester.tapAt(onDial(tester, 3));
    await tester.pumpAndSettle();
    expect(readout(tester), '3', reason: 'just above the base line on the right is a small axis');
  });

  testWidgets('dragging down the dial turns it and never closes the sheet', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    await tester.dragFrom(onDial(tester, 120), const Offset(0, 160));
    await tester.pumpAndSettle();
    expect(dial(), findsOneWidget, reason: 'the sheet is still open');
    expect(readout(tester), isNot(isEmpty));
  });

  testWidgets('−5 −1 +1 +5 fine-tune and wrap round at 180', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    await tester.tapAt(onDial(tester, 180, 150));
    await tester.pumpAndSettle();
    await tapLabel(tester, 'Axis plus 1');
    expect(readout(tester), '1');
    await tapLabel(tester, 'Axis minus 1');
    expect(readout(tester), '180');
    await tapLabel(tester, 'Axis minus 5');
    await tapLabel(tester, 'Axis minus 1');
    await tapLabel(tester, 'Axis minus 1');
    expect(readout(tester), '173');
    await tester.tap(find.text('Use 173°'));
    await tester.pumpAndSettle();
    expect(find.text('173°'), findsOneWidget);
  });

  testWidgets('tapping the number types a value on the same screen; the dial follows', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    expect(find.text('Drag the dial, or tap the box to type'), findsOneWidget, reason: 'the box says it can be typed in');
    await tester.enterText(find.byType(TextField), '200');
    await tester.pumpAndSettle();
    expect(find.text('Between 1 and 180'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '133');
    await tester.pumpAndSettle();
    expect(find.text('Between 1 and 180'), findsNothing);
    expect(find.bySemanticsLabel('Axis dial, 133°'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(dial(), findsOneWidget, reason: 'Done only hides the keyboard');
    await tester.tap(find.text('Use 133°'));
    await tester.pumpAndSettle();
    expect(find.text('133°'), findsOneWidget);
  });

  testWidgets('every 5° is a quick pick, Ends in ·0 or ·5; it sets the dial and Use picks it', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    for (final a in ['10°', '90°', '180°']) {
      expect(find.bySemanticsLabel(a), findsOneWidget);
    }
    await tester.tap(find.text('Ends in ·5'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('180°'), findsNothing);
    await tester.ensureVisible(find.bySemanticsLabel('175°'));
    await tapLabel(tester, '175°');
    expect(dial(), findsOneWidget, reason: 'a quick pick doesn’t close the sheet');
    expect(readout(tester), '175');
    await tester.tap(find.text('Use 175°'));
    await tester.pumpAndSettle();
    expect(find.text('175°'), findsOneWidget);

    await openAxis(tester, 'Right');
    expect(find.bySemanticsLabel('Axis dial, 175°'), findsOneWidget, reason: 'the dial shows the saved axis');
    expect(readout(tester), '175');
  });

  testWidgets('the other eye’s axis is one tap away, as Same or Mirror', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    await tester.tapAt(onDial(tester, 175));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use 175°'));
    await tester.pumpAndSettle();

    await setCyl(tester, 'Left', '-0.50');
    await openAxis(tester, 'Left');
    expect(find.text('Right eye is 175°'), findsOneWidget);
    expect(find.bySemanticsLabel('Same 175°'), findsOneWidget);
    await tester.ensureVisible(find.bySemanticsLabel('Mirror 5°'));
    await tapLabel(tester, 'Mirror 5°');
    expect(readout(tester), '5');
    await tester.tap(find.text('Use 5°'));
    await tester.pumpAndSettle();
    expect(find.text('5°'), findsOneWidget, reason: 'left eye mirrored to 5°');
    expect(find.text('175°'), findsOneWidget, reason: 'right eye unchanged');
  });

  testWidgets('90 and 180 mirror to themselves, so only Same is offered', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    await tester.ensureVisible(find.bySemanticsLabel('180°'));
    await tapLabel(tester, '180°');
    await tester.tap(find.text('Use 180°'));
    await tester.pumpAndSettle();
    await setCyl(tester, 'Left', '-0.50');
    await openAxis(tester, 'Left');
    expect(find.bySemanticsLabel('Same 180°'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Mirror')), findsNothing);
  });

  testWidgets('a wrong quick pick is fixed by another tap; nothing is saved until Use', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    await tester.ensureVisible(find.bySemanticsLabel('170°'));
    await tapLabel(tester, '170°');
    await tapLabel(tester, '160°');
    expect(readout(tester), '160');
    expect(find.bySemanticsLabel('Axis dial, 160°'), findsOneWidget);
    expect(tester.getSemantics(find.bySemanticsLabel('160°')), isSemantics(isSelected: true));
    expect(tester.getSemantics(find.bySemanticsLabel('170°')), isSemantics(isSelected: false));

    await tester.tapAt(const Offset(20, 20)); // close without Use
    await tester.pumpAndSettle();
    expect(find.text('160°'), findsNothing, reason: 'closing without Use saves nothing');
    expect(find.text('170°'), findsNothing);
  });

  // Review of T-005: picking the dial's own value after a typing mistake left Use disabled.
  testWidgets('after a typing mistake, picking the same value again shows it and allows Use', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    await tester.ensureVisible(find.bySemanticsLabel('90°'));
    await tapLabel(tester, '90°');
    await tester.enterText(find.byType(TextField), '200');
    await tester.pumpAndSettle();
    expect(find.text('Between 1 and 180'), findsOneWidget);
    await tester.ensureVisible(find.bySemanticsLabel('90°'));
    await tapLabel(tester, '90°');
    expect(readout(tester), '90');
    expect(find.text('Between 1 and 180'), findsNothing);
    await tester.tap(find.text('Use 90°'));
    await tester.pumpAndSettle();
    expect(find.text('90°'), findsOneWidget);
  });
}
