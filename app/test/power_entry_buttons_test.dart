// T-003 QA: the Buttons power picker (big Minus / Plus, tabs, rows of four, no
// scrolling) and its smart start. Adds to the developer's power_entry_test.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/core/clarity.dart';
import 'package:optibook/core/optics.dart';

import 'support/test_app.dart';

void main() {
  Future<void> openRxForm(WidgetTester tester, {Size? screen}) async {
    final router = await pumpOptiBook(tester);
    if (screen != null) {
      // A smaller "normal" phone than the harness's default 392 x 873.
      tester.view.physicalSize = screen * 2;
      tester.view.devicePixelRatio = 2;
    }
    await tester.pumpAndSettle();
    router.push('/prescriptions/new?customerId=c1');
    await tester.pumpAndSettle();
  }

  /// Opens a box of the power grid on the Buttons picker (the Buttons / Number pad
  /// choice is remembered, so always choose it).
  Future<void> open(WidgetTester tester, String box) async {
    await tester.ensureVisible(find.bySemanticsLabel(RegExp('^$box')));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^$box')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buttons'));
    await tester.pumpAndSettle();
  }

  Future<void> tapLabel(WidgetTester tester, String label) async {
    await tester.tap(find.bySemanticsLabel(label));
    await tester.pumpAndSettle();
  }

  Future<void> closeSheet(WidgetTester tester) async {
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
  }

  bool isSelected(WidgetTester tester, String label) =>
      isSemantics(isSelected: true).matches(tester.getSemantics(find.bySemanticsLabel(label)), {});

  String? selectedTab(WidgetTester tester) {
    for (final t in ['0–6', '7–13', '14–20']) {
      final f = find.text(t);
      if (f.evaluate().isEmpty) continue;
      final node = tester.getSemantics(f);
      if (isSemantics(isSelected: true).matches(node, {})) return t;
    }
    return null;
  }

  /// Every value [v] of [from]..[to] (absolute whole numbers) with [sign] is on screen,
  /// tappable without scrolling, and the picker does not scroll at all.
  void expectAllVisible(WidgetTester tester, Iterable<double> values) {
    for (final v in values) {
      expect(find.bySemanticsLabel(Optics.power(v)).hitTestable(), findsOneWidget, reason: Optics.power(v));
    }
    final scrollable = find
        .ancestor(of: find.bySemanticsLabel(Optics.power(values.first)), matching: find.byType(Scrollable))
        .first;
    final pos = tester.state<ScrollableState>(scrollable).position;
    expect(pos.maxScrollExtent, 0, reason: 'the picker needs no scrolling');
  }

  Iterable<double> sph(double from, double to) => Optics.sphValues.where((v) => v >= from && v <= to);

  group('AC1: SPH buttons', () {
    testWidgets('tabs 0–6, 7–13, 14–20, each with only its own values, and none scrolls', (tester) async {
      await openRxForm(tester);
      await open(tester, 'Right SPH');
      expect(find.text('0–6'), findsOneWidget);
      expect(find.text('7–13'), findsOneWidget);
      expect(find.text('14–20'), findsOneWidget);
      expect(selectedTab(tester), '0–6');

      expectAllVisible(tester, sph(-6.75, 0).toList().reversed);
      expect(find.bySemanticsLabel('-7.00'), findsNothing, reason: '-7.00 is on 7–13, not 0–6');

      await tester.tap(find.text('7–13'));
      await tester.pumpAndSettle();
      expectAllVisible(tester, sph(-13.75, -7).toList().reversed);
      expect(find.bySemanticsLabel('-6.75'), findsNothing);
      expect(find.bySemanticsLabel('-14.00'), findsNothing);

      await tester.tap(find.text('14–20'));
      await tester.pumpAndSettle();
      expectAllVisible(tester, sph(-20, -14).toList().reversed);
      expect(find.bySemanticsLabel('-13.75'), findsNothing);

      await tapLabel(tester, 'Plus');
      expectAllVisible(tester, sph(14, 20));
      expect(find.bySemanticsLabel('-14.00'), findsNothing);
    });

    testWidgets('no scrolling on a smaller phone (360 x 740) either', (tester) async {
      await openRxForm(tester, screen: const Size(360, 740));
      await open(tester, 'Right SPH');
      expectAllVisible(tester, sph(-6.75, 0).toList().reversed);
      await tester.tap(find.text('14–20'));
      await tester.pumpAndSettle();
      expectAllVisible(tester, sph(-20, -14).toList().reversed);
      expect(find.bySemanticsLabel('Minus').hitTestable(), findsOneWidget);
      expect(find.bySemanticsLabel('Plus').hitTestable(), findsOneWidget);
    });

    testWidgets('rows of four, one row per whole number, every value in a fixed place', (tester) async {
      await openRxForm(tester);
      await open(tester, 'Right SPH');
      for (final whole in [0, 2, 6]) {
        final row = [for (var q = 0; q < 4; q++) -(whole + q / 4)];
        final centres = [for (final v in row) tester.getCenter(find.bySemanticsLabel(Optics.power(v)))];
        for (var i = 1; i < 4; i++) {
          expect(centres[i].dy, closeTo(centres[0].dy, 0.5), reason: 'row $whole is one line');
          expect(centres[i].dx, greaterThan(centres[i - 1].dx), reason: 'row $whole left to right');
        }
      }
      // Columns line up: -1.25 is above -2.25.
      expect(
        tester.getCenter(find.bySemanticsLabel('-1.25')).dx,
        closeTo(tester.getCenter(find.bySemanticsLabel('-2.25')).dx, 0.5),
      );
      expect(
        tester.getCenter(find.bySemanticsLabel('-1.25')).dy,
        lessThan(tester.getCenter(find.bySemanticsLabel('-2.25')).dy),
      );
      // 0.00 is shown under both signs.
      await tapLabel(tester, 'Plus');
      expect(find.bySemanticsLabel('0.00').hitTestable(), findsOneWidget);
    });

    testWidgets('one tap picks and closes', (tester) async {
      await openRxForm(tester);
      await open(tester, 'Right SPH');
      expect(find.text('Right eye · SPH'), findsOneWidget);
      await tapLabel(tester, '-4.25');
      expect(find.text('Right eye · SPH'), findsNothing, reason: 'the sheet closed');
      expect(find.bySemanticsLabel(RegExp(r'^Right SPH -4\.25')), findsOneWidget);
    });
  });

  group('AC2: sign colours', () {
    Color? materialColour(WidgetTester tester, String label) => tester
        .widget<Material>(find.descendant(of: find.bySemanticsLabel(label), matching: find.byType(Material)).first)
        .color;

    /// The colour of the sign (first span) of a value button.
    Color? signColour(WidgetTester tester, String label) {
      final rich = tester.widget<RichText>(
        find.descendant(of: find.bySemanticsLabel(label), matching: find.byType(RichText)).first,
      );
      final spans = <InlineSpan>[];
      rich.text.visitChildren((s) {
        if (s is TextSpan && s.text != null) spans.add(s);
        return true;
      });
      final sign = spans.first as TextSpan;
      expect(sign.text, anyOf('−', '+'), reason: '$label starts with its sign');
      return sign.style?.color;
    }

    for (final dark in [false, true]) {
      testWidgets('${dark ? 'dark' : 'light'}: Minus is blue, Plus is amber, and each value shows its sign in that colour',
          (tester) async {
        await openRxForm(tester);
        if (dark) {
          tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
          addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
          await tester.pumpAndSettle();
        }
        await open(tester, 'Right SPH');
        final c = Clarity.of(tester.element(find.text('Right eye · SPH')));
        expect(materialColour(tester, 'Minus'), c.accent, reason: 'chosen Minus is filled blue');
        expect(materialColour(tester, 'Plus'), isNot(c.waiting), reason: 'Plus not chosen');
        for (final v in ['-0.25', '-3.50', '-6.75']) {
          expect(signColour(tester, v), c.accent, reason: v);
        }

        await tapLabel(tester, 'Plus');
        expect(materialColour(tester, 'Plus'), c.waiting, reason: 'chosen Plus is filled amber');
        expect(materialColour(tester, 'Minus'), isNot(c.accent));
        for (final v in ['+0.25', '+3.50', '+6.75']) {
          expect(signColour(tester, v), c.waiting, reason: v);
        }
      });
    }
  });

  group('AC3: smart start', () {
    testWidgets('nothing to go by: Minus and 0–6', (tester) async {
      await openRxForm(tester);
      await open(tester, 'Left SPH');
      expect(isSelected(tester, 'Minus'), isTrue);
      expect(selectedTab(tester), '0–6');
    });

    testWidgets('the right eye follows the left too, sign and tab', (tester) async {
      await openRxForm(tester);
      await open(tester, 'Left SPH');
      await tapLabel(tester, 'Plus');
      await tester.tap(find.text('7–13'));
      await tester.pumpAndSettle();
      await tapLabel(tester, '+9.00');
      await open(tester, 'Right SPH');
      expect(isSelected(tester, 'Plus'), isTrue);
      expect(selectedTab(tester), '7–13');
    });

    testWidgets('a filled box opens on its own sign and tab, not the other eye\'s', (tester) async {
      await openRxForm(tester);
      await open(tester, 'Right SPH');
      await tapLabel(tester, 'Plus');
      await tester.tap(find.text('14–20'));
      await tester.pumpAndSettle();
      await tapLabel(tester, '+15.00');
      await open(tester, 'Left SPH');
      await tapLabel(tester, 'Minus');
      await tester.tap(find.text('0–6'));
      await tester.pumpAndSettle();
      await tapLabel(tester, '-2.00');

      await open(tester, 'Left SPH');
      expect(isSelected(tester, 'Minus'), isTrue);
      expect(selectedTab(tester), '0–6');
      expect(isSelected(tester, '-2.00'), isTrue, reason: 'the current value is highlighted');
      await closeSheet(tester);

      await open(tester, 'Right SPH');
      expect(isSelected(tester, 'Plus'), isTrue);
      expect(selectedTab(tester), '14–20');
      expect(isSelected(tester, '+15.00'), isTrue);
    });

    testWidgets('the suggestion comes from the same column: CYL follows CYL, not SPH', (tester) async {
      await openRxForm(tester);
      await open(tester, 'Right SPH');
      await tapLabel(tester, 'Plus');
      await tapLabel(tester, '+2.00');
      await open(tester, 'Left CYL');
      expect(isSelected(tester, 'Minus'), isTrue, reason: 'the right CYL is empty, so Minus');
      await closeSheet(tester);

      await open(tester, 'Right CYL');
      await tapLabel(tester, 'Plus');
      await tapLabel(tester, '+1.00');
      await open(tester, 'Left CYL');
      expect(isSelected(tester, 'Plus'), isTrue, reason: 'follows the right CYL');
    });

    testWidgets('the other eye at 0.00 gives no sign: Minus', (tester) async {
      await openRxForm(tester);
      await open(tester, 'Right SPH');
      await tapLabel(tester, 'Plus');
      await tapLabel(tester, '0.00');
      await open(tester, 'Left SPH');
      expect(isSelected(tester, 'Minus'), isTrue);
    });
  });

  group('AC4: CYL', () {
    testWidgets('0.00 to 6.00 on one screen with no tabs, both signs', (tester) async {
      await openRxForm(tester);
      await open(tester, 'Right CYL');
      expect(find.text('0–6'), findsNothing);
      expectAllVisible(tester, Optics.cylValues.where((v) => v <= 0).toList().reversed);
      await tapLabel(tester, 'Plus');
      expectAllVisible(tester, Optics.cylValues.where((v) => v >= 0));
    });

    testWidgets('picking 0.00 means no cylinder and clears the AXIS', (tester) async {
      await openRxForm(tester);
      await open(tester, 'Right CYL');
      await tapLabel(tester, '-1.25');
      await tester.tap(find.bySemanticsLabel(RegExp('^Right axis')));
      await tester.pumpAndSettle();
      // The axis picker (T-005): a quick pick sets the dial, Use picks it.
      await tester.ensureVisible(find.bySemanticsLabel('90°'));
      await tester.tap(find.bySemanticsLabel('90°'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use 90°'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp(r'^Right axis 90°')), findsOneWidget);

      await open(tester, 'Right CYL');
      await tapLabel(tester, '0.00');
      expect(find.bySemanticsLabel(RegExp(r'^Right axis not set')), findsOneWidget);
    });
  });

  group('AC5: ADD', () {
    testWidgets('no sign buttons; +0.75 to +3.50 on one screen, lined up by whole number', (tester) async {
      await openRxForm(tester);
      await open(tester, 'Right ADD');
      expect(find.bySemanticsLabel('Minus'), findsNothing);
      expect(find.bySemanticsLabel('Plus'), findsNothing);
      expect(find.text('0–6'), findsNothing);
      expectAllVisible(tester, Optics.addValues);
      double x(String v) => tester.getCenter(find.bySemanticsLabel(v)).dx;
      double y(String v) => tester.getCenter(find.bySemanticsLabel(v)).dy;
      expect(x('+0.75'), closeTo(x('+1.75'), 0.5), reason: '0.75 sits in the last slot');
      expect(x('+1.00'), closeTo(x('+3.00'), 0.5));
      expect(y('+0.75'), lessThan(y('+1.00')));
      expect(y('+3.00'), closeTo(y('+3.50'), 0.5));
    });
  });

  group('AC6: number pad, remembered choice, highlight, Clear', () {
    testWidgets('the Number pad choice is remembered for the next box', (tester) async {
      await openRxForm(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('^Right SPH')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Number pad'));
      await tester.pumpAndSettle();
      await closeSheet(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('^Left CYL')));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.backspace_outlined), findsOneWidget, reason: 'opens on the number pad');
      await tester.tap(find.text('Buttons'));
      await tester.pumpAndSettle();
      await closeSheet(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('^Left SPH')));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Minus'), findsOneWidget, reason: 'back on Buttons');
      expect(find.byIcon(Icons.backspace_outlined), findsNothing);
    });

    testWidgets('the number pad types a plus value from the smart sign and keeps it', (tester) async {
      await openRxForm(tester);
      await open(tester, 'Left SPH');
      await tapLabel(tester, 'Plus');
      await tapLabel(tester, '+2.50');
      await tester.tap(find.bySemanticsLabel(RegExp('^Right SPH')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Number pad'));
      await tester.pumpAndSettle();
      for (final k in ['2', '7', '5']) {
        await tester.tap(find.text(k).last);
        await tester.pump();
      }
      expect(find.text('= +2.75'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp(r'^Right SPH \+2\.75')), findsOneWidget);
      await open(tester, 'Right SPH'); // back to Buttons for the next tests
      await closeSheet(tester);
    });

    testWidgets('Clear empties the box', (tester) async {
      await openRxForm(tester);
      await open(tester, 'Right ADD');
      await tapLabel(tester, '+2.00');
      expect(find.bySemanticsLabel(RegExp(r'^Right ADD \+2\.00')), findsOneWidget);
      await open(tester, 'Right ADD');
      expect(isSelected(tester, '+2.00'), isTrue);
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp(r'^Right ADD not set')), findsOneWidget);
    });
  });

  testWidgets('the calculator uses the same picker and smart start', (tester) async {
    final router = await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    router.push('/calculator');
    await tester.pumpAndSettle();
    await open(tester, 'Right SPH');
    await tapLabel(tester, 'Plus');
    await tapLabel(tester, '+1.75');
    await open(tester, 'Left SPH');
    expect(isSelected(tester, 'Plus'), isTrue);
    await tapLabel(tester, '+1.50');
    expect(find.bySemanticsLabel(RegExp(r'^Left SPH \+1\.50')), findsOneWidget);
  });
}
