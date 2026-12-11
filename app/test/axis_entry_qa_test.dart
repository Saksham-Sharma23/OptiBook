import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show BottomSheet, MaterialApp, TextField;
import 'package:optibook/data/providers.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';

import 'support/test_app.dart';

// T-005 QA: the AXIS picker's criteria that axis_entry_test.dart doesn't cover:
// one screen (AC1), the picture and the per-button lines (AC3), the dial during a
// drag and its 5° ticks (AC6), +5 / −5 wrapping (AC7), the keyboard and the 1–180
// edges (AC8), Clear (AC5), which page of quick picks opens (AC2), no Same / Mirror
// without the other eye's axis (AC4), and nothing saved without Use.
void main() {
  Future<_Demo> openRxForm(
    WidgetTester tester, [
    String path = '/prescriptions/new?customerId=c1',
    Size? screen,
  ]) async {
    final router = await pumpOptiBook(tester);
    if (screen != null) {
      tester.view.physicalSize = screen * 2;
      tester.view.devicePixelRatio = 2;
    }
    await tester.pumpAndSettle();
    router.push(path);
    await tester.pumpAndSettle();
    return _Demo(ProviderScope.containerOf(tester.element(find.byType(MaterialApp))));
  }

  Future<void> tapLabel(WidgetTester tester, String label) async {
    await tester.tap(find.bySemanticsLabel(label));
    await tester.pumpAndSettle();
  }

  /// Taps a box of the power grid, scrolled into view first (on a small phone the
  /// form's bottom bar can cover it).
  Future<void> tapBox(WidgetTester tester, String box) async {
    final f = find.bySemanticsLabel(RegExp('^$box'));
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> setCyl(WidgetTester tester, String eye, String value) async {
    await tapBox(tester, '$eye CYL');
    await tester.tap(find.text('Buttons'));
    await tester.pumpAndSettle();
    await tapLabel(tester, value);
  }

  Future<void> openAxis(WidgetTester tester, String eye) => tapBox(tester, '$eye axis');

  Finder dial() => find.bySemanticsLabel(RegExp('^Axis dial'));

  /// The axis box in the sheet (the form underneath has text fields too).
  Finder box() => find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField));

  Offset centreOf(WidgetTester tester) {
    final r = tester.getRect(dial());
    return Offset(r.center.dx, r.bottom - 22);
  }

  Offset onDial(WidgetTester tester, double degrees, [double fromCentre = 100]) {
    final a = degrees * math.pi / 180;
    return centreOf(tester) + Offset(math.cos(a), -math.sin(a)) * fromCentre;
  }

  String readout(WidgetTester tester) => tester.widget<TextField>(box()).controller!.text;

  /// The painters of a private CustomPainter type (their `axis` / `endRight`
  /// fields are public, so they can be read).
  List<dynamic> painters(WidgetTester tester, String type) => [
    for (final w in tester.widgetList<CustomPaint>(find.byType(CustomPaint)))
      if (w.painter != null && w.painter.runtimeType.toString() == type) w.painter,
  ];

  dynamic tabo(WidgetTester tester) => painters(tester, '_TaboPainter').single;

  Future<void> saveAxisWithDial(WidgetTester tester, String eye, double degrees) async {
    await openAxis(tester, eye);
    await tester.tapAt(onDial(tester, degrees));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use ${degrees.round()}°'));
    await tester.pumpAndSettle();
  }

  testWidgets('AC1 + AC3: one screen, no tabs; 18 quick picks each with a line at its own angle', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');

    expect(find.text('Buttons'), findsNothing, reason: 'no Buttons / Type tabs');
    expect(dial(), findsOneWidget);
    expect(box(), findsOneWidget, reason: 'typing is on the same screen');
    for (final l in ['Axis minus 5', 'Axis minus 1', 'Axis plus 1', 'Axis plus 5']) {
      expect(find.bySemanticsLabel(l), findsOneWidget);
    }
    expect(find.text('Use'), findsOneWidget);
    expect(find.text('Ends in ·0'), findsOneWidget);

    expect([for (final p in painters(tester, '_AxisGlyph')) p.axis as int], [for (var a = 10; a <= 180; a += 10) a]);
    await tester.tap(find.text('Ends in ·5'));
    await tester.pumpAndSettle();
    expect([for (final p in painters(tester, '_AxisGlyph')) p.axis as int], [for (var a = 5; a <= 175; a += 10) a]);
    expect(tabo(tester).axis, isNull, reason: 'switching the page of quick picks sets nothing');
  });

  testWidgets('round 3: on a 360 x 780 phone the whole sheet fits, Same / Mirror included, without scrolling',
      (tester) async {
    await openRxForm(tester, '/prescriptions/new?customerId=c1', const Size(360, 780));
    await setCyl(tester, 'Right', '-0.75');
    await saveAxisWithDial(tester, 'Right', 175);
    await setCyl(tester, 'Left', '-0.50');
    await openAxis(tester, 'Left');
    expect(tester.takeException(), isNull, reason: 'no overflow');
    final labels = [
      'Same 175°',
      'Mirror 5°',
      'Axis minus 5',
      'Axis plus 5',
      for (var a = 5; a <= 175; a += 10) '$a°',
    ];
    for (final l in labels) {
      expect(find.bySemanticsLabel(l).hitTestable(), findsOneWidget, reason: l);
    }
    expect(find.text('Use').hitTestable(), findsOneWidget);
    expect(find.text('Clear').hitTestable(), findsOneWidget);
    final scrollable = find.ancestor(of: dial(), matching: find.byType(Scrollable)).first;
    expect(tester.state<ScrollableState>(scrollable).position.maxScrollExtent, 0);
  });

  testWidgets('AC6: during a drag the line follows the finger, and the sheet neither moves nor scrolls',
      (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    final at = tester.getRect(dial());

    final g = await tester.startGesture(onDial(tester, 30));
    await tester.pump();
    expect(readout(tester), '30');
    expect(tabo(tester).axis, 30);
    await g.moveTo(onDial(tester, 60));
    await tester.pump();
    expect(tabo(tester).axis, 60, reason: 'the line follows while the finger is down');
    await g.moveTo(onDial(tester, 151));
    await tester.pump();
    expect(readout(tester), '151');
    expect(tabo(tester).axis, 151);

    // Down past the left end: stays at 180, drawn on the left; the sheet stays put.
    for (var i = 0; i < 8; i++) {
      await g.moveBy(const Offset(0, 30));
      await tester.pump();
    }
    expect(readout(tester), '180');
    expect(tabo(tester).endRight, isFalse, reason: 'drawn on the finger’s (left) side');
    expect(tester.getRect(dial()), at, reason: 'dragging the dial doesn’t drag the sheet down');

    // Back up and well above: no scrolling of the sheet either.
    for (var i = 0; i < 16; i++) {
      await g.moveBy(const Offset(0, -30));
      await tester.pump();
    }
    expect(tester.getRect(dial()), at, reason: 'dragging the dial doesn’t scroll the sheet');
    await g.up();
    await tester.pumpAndSettle();
    expect(dial(), findsOneWidget);
    expect(tester.getRect(dial()), at);
  });

  testWidgets('round 3: past the right end the axis is 180 drawn on the right', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    await tester.tapAt(centreOf(tester) + const Offset(110, 15));
    await tester.pumpAndSettle();
    expect(readout(tester), '180');
    expect(tabo(tester).endRight, isTrue);
    await tester.tapAt(centreOf(tester) + const Offset(-110, 15));
    await tester.pumpAndSettle();
    expect(readout(tester), '180');
    expect(tabo(tester).endRight, isFalse);
  });

  testWidgets('AC6: the phone ticks at every 5° while the dial is dragged', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');

    final clicks = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') clicks.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    final g = await tester.startGesture(onDial(tester, 86));
    await tester.pump();
    for (var d = 87; d <= 96; d++) {
      await g.moveTo(onDial(tester, d.toDouble()));
      await tester.pump();
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(readout(tester), '96');
    expect(clicks, ['HapticFeedbackType.selectionClick', 'HapticFeedbackType.selectionClick'],
        reason: 'one tick at 90 and one at 95, none in between');
  });

  testWidgets('AC7: +5 and −5 wrap round too (178 + 5 is 3, 3 − 5 is 178)', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    await tester.enterText(box(), '178');
    await tester.pumpAndSettle();
    await tapLabel(tester, 'Axis plus 5');
    expect(readout(tester), '3');
    expect(tabo(tester).axis, 3);
    await tapLabel(tester, 'Axis minus 5');
    expect(readout(tester), '178');
    await tapLabel(tester, 'Axis plus 1');
    await tapLabel(tester, 'Axis plus 1');
    expect(readout(tester), '180');
    await tester.tap(find.text('Use 180°'));
    await tester.pumpAndSettle();
    expect(find.text('180°'), findsOneWidget);
  });

  testWidgets('AC8: no keyboard until the box is tapped; the keyboard’s Done only hides it', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(box());
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue, reason: 'tapping the box brings the keyboard');
    tester.testTextInput.enterText('64');
    await tester.pumpAndSettle();
    expect(tabo(tester).axis, 64, reason: 'the dial follows the typing');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse, reason: 'Done hides the keyboard');
    expect(dial(), findsOneWidget, reason: 'Done doesn’t close the sheet');
    expect(find.text('Use 64°'), findsOneWidget);

    await tester.binding.handlePopRoute(); // the phone's Back
    await tester.pumpAndSettle();
    expect(dial(), findsNothing);
    expect(find.text('64°'), findsNothing, reason: 'Done and Back save nothing');
    expect(find.bySemanticsLabel(RegExp(r'^Right axis not set')), findsOneWidget);
  });

  testWidgets('AC8: 0 means 180; 1 and 180 are allowed; 181 says so and Use can’t pick it', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');

    await tester.enterText(box(), '0');
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Axis dial, 180°'), findsOneWidget);
    expect(find.text('Use 180°'), findsOneWidget);
    expect(find.text('Between 1 and 180'), findsNothing);

    await tester.enterText(box(), '1');
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Axis dial, 1°'), findsOneWidget);
    expect(find.text('Between 1 and 180'), findsNothing);

    await tester.enterText(box(), '181');
    await tester.pumpAndSettle();
    expect(find.text('Between 1 and 180'), findsOneWidget);
    await tester.tap(find.text('Use 1°'));
    await tester.pumpAndSettle();
    expect(dial(), findsOneWidget, reason: 'Use is off while the box is out of range');

    // Very long or non-digit input: only up to three digits are taken (a full box
    // refuses more, as any Flutter length limit does, so empty it first).
    await tester.enterText(box(), '');
    await tester.pumpAndSettle();
    await tester.enterText(box(), '12345');
    await tester.pumpAndSettle();
    expect(readout(tester), '123');
    expect(tabo(tester).axis, 123);
    await tester.enterText(box(), '4a5');
    await tester.pumpAndSettle();
    expect(readout(tester), '45');

    await tester.enterText(box(), '0');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use 180°'));
    await tester.pumpAndSettle();
    expect(find.text('180°'), findsOneWidget, reason: 'typed 0 is saved as 180');
  });

  testWidgets('Use does nothing before an axis is chosen', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    await tester.tap(find.text('Use'));
    await tester.pumpAndSettle();
    expect(dial(), findsOneWidget);
  });

  testWidgets('AC5: Clear still clears a saved axis', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await saveAxisWithDial(tester, 'Right', 87);
    expect(find.text('87°'), findsOneWidget);
    await openAxis(tester, 'Right');
    expect(tabo(tester).axis, 87, reason: 'opens on the saved axis');
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(dial(), findsNothing);
    expect(find.text('87°'), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'^Right axis not set, needed')), findsOneWidget);
  });

  testWidgets('changing the dial then going Back keeps the axis that was saved', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await saveAxisWithDial(tester, 'Right', 87);
    await openAxis(tester, 'Right');
    await tapLabel(tester, 'Axis plus 5');
    await tester.ensureVisible(find.bySemanticsLabel('120°'));
    await tapLabel(tester, '120°');
    expect(readout(tester), '120');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(dial(), findsNothing);
    expect(find.text('87°'), findsOneWidget);
    expect(find.text('120°'), findsNothing);
  });

  testWidgets('AC2 + AC4: an empty box opens on ·5 when the other eye ends in 5; Same picks it; '
      'the box’s own value wins next time', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await saveAxisWithDial(tester, 'Right', 175);
    await setCyl(tester, 'Left', '-0.50');

    await openAxis(tester, 'Left');
    expect([for (final p in painters(tester, '_AxisGlyph')) p.axis as int].first, 5, reason: 'opens on ·5');
    expect(tabo(tester).axis, isNull, reason: 'the other eye only suggests; nothing is set yet');
    await tester.ensureVisible(find.bySemanticsLabel('Same 175°'));
    await tapLabel(tester, 'Same 175°');
    expect(dial(), findsOneWidget, reason: 'Same only sets the dial');
    expect(readout(tester), '175');
    await tester.tap(find.text('Ends in ·0'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.bySemanticsLabel('90°'));
    await tapLabel(tester, '90°');
    await tester.tap(find.text('Use 90°'));
    await tester.pumpAndSettle();
    expect(find.text('90°'), findsOneWidget);

    await openAxis(tester, 'Left');
    expect([for (final p in painters(tester, '_AxisGlyph')) p.axis as int].first, 10,
        reason: 'the box’s own 90 opens ·0, though the right eye ends in 5');
  });

  testWidgets('AC4: no Same / Mirror while the other eye has no axis', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    final chips = find.bySemanticsLabel(RegExp(r'^(Same|Mirror) \d'));
    expect(find.textContaining('eye is'), findsNothing);
    expect(chips, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await setCyl(tester, 'Left', '-0.50'); // the left eye has a CYL but no axis yet
    await openAxis(tester, 'Right');
    expect(find.textContaining('eye is'), findsNothing);
    expect(chips, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await saveAxisWithDial(tester, 'Left', 30); // now it has one: both chips show
    await openAxis(tester, 'Right');
    expect(find.text('Left eye is 30°'), findsOneWidget);
    expect(chips, findsNWidgets(2));
  });

  testWidgets('an existing prescription: the picker opens on its axis and Use saves it with the Rx', (tester) async {
    final app = await openRxForm(tester, '/prescriptions/rx1/edit'); // demo: right 90°, left 85°
    await openAxis(tester, 'Left');
    expect(tabo(tester).axis, 85);
    expect(readout(tester), '85');
    expect([for (final p in painters(tester, '_AxisGlyph')) p.axis as int].first, 5, reason: '85 opens on ·5');
    expect(find.text('Right eye is 90°'), findsOneWidget);
    expect(find.bySemanticsLabel('Same 90°'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Mirror')), findsNothing);

    await tapLabel(tester, 'Axis plus 1');
    await tapLabel(tester, 'Axis plus 1');
    await tester.tap(find.text('Use 87°'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save prescription'));
    await tester.tap(find.text('Save prescription'));
    await tester.pumpAndSettle();

    final saved = app.db.prescriptions['rx1']!;
    expect(saved.left.axis, 87);
    expect(saved.right.axis, 90, reason: 'the other eye is untouched');
  });

  // The QA bugs of T-005 (P3, section 5 of the task). Skipped so the suite stays
  // green; remove `skip` when the bug is fixed.

  testWidgets('QA bug 1: an old record with axis 0 (the rules allow 0) opens as 180, not "Use 0°"', (tester) async {
    final router = await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    final app = _Demo(ProviderScope.containerOf(tester.element(find.byType(MaterialApp))));
    final old = app.db.prescriptions['rx1']!;
    app.db.prescriptions.put(old.copyWith(left: old.left.copyWith(axis: () => 0)));
    router.push('/prescriptions/rx1/edit');
    await tester.pumpAndSettle();
    await openAxis(tester, 'Left');
    expect(find.text('Use 0°'), findsNothing, reason: '0 means 180 (AC8)');
    expect(find.text('Use 180°'), findsOneWidget);
  }, skip: true);

  testWidgets('QA bug 2: touching exactly on the base line, left of the centre, draws 180 on the left',
      (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    // A point whose local y is exactly the dial centre's (dy == 0.0).
    final r = tester.getRect(dial());
    await tester.tapAt(r.topLeft + Offset(r.width / 2 - 110, r.height - 22));
    await tester.pumpAndSettle();
    expect(readout(tester), '180');
    expect(tabo(tester).endRight, isFalse, reason: 'the finger is on the left');
  }, skip: true);

  testWidgets('QA bug 3: a quick drag that jumps over 90° still ticks once', (tester) async {
    await openRxForm(tester);
    await setCyl(tester, 'Right', '-0.75');
    await openAxis(tester, 'Right');
    final clicks = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') clicks.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    // A fast finger: two touch events 6° apart, 87° then 93°.
    final g = await tester.startGesture(onDial(tester, 87));
    await tester.pump();
    await g.moveTo(onDial(tester, 93));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(readout(tester), '93');
    expect(clicks, hasLength(1), reason: 'the dial crossed 90°');
  }, skip: true);
}

/// Reads the demo database behind the app.
class _Demo {
  _Demo(this.container);
  final ProviderContainer container;
  MemoryDatabase get db => container.read(memoryDatabaseProvider);
}
