import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/core/optics.dart';
import 'package:optibook/data/models/prescription.dart';
import 'package:optibook/features/orders/lens_order.dart';

import 'support/test_app.dart';

// T-002: ordering lenses from a supplier in the form stock lenses are labelled
// with (BR-RX-07): SPH and CYL of the same sign, cross powers flagged.
void main() {
  EyePower p(double? sph, [double? cyl, int? axis, double? add]) => EyePower(sph: sph, cyl: cyl, axis: axis, add: add);

  group('Supplier form (BR-RX-07)', () {
    void expectForm(EyePower written, EyePower ordered, {required bool transposed, bool cross = false}) {
      final s = Optics.supplierForm(written);
      expect([s.power.sph, s.power.cyl, s.power.axis, s.power.add], [ordered.sph, ordered.cyl, ordered.axis, ordered.add]);
      expect(s.transposed, transposed, reason: 'transposed');
      expect(s.cross, cross, reason: 'cross');
    }

    test('opposite signs, smaller cylinder: transposed to a same-sign stock power', () {
      expectForm(p(2, -1, 90), p(1, 1, 180), transposed: true);
      expectForm(p(-2, 1, 10), p(-1, -1, 100), transposed: true);
      expectForm(p(3, -1, 100), p(2, 1, 10), transposed: true);
    });

    test('opposite signs, equal sizes: a plain cylinder', () {
      expectForm(p(1, -1, 90), p(0, 1, 180), transposed: true);
    });

    test('opposite signs, bigger cylinder: a cross, in minus-cylinder form', () {
      expectForm(p(1, -2.5, 90), p(1, -2.5, 90), transposed: false, cross: true);
      expectForm(p(-1, 3, 90), p(2, -3, 180), transposed: true, cross: true);
    });

    test('same signs, a sphere alone, a plano sphere or no power: as written', () {
      expectForm(p(-2, -1, 180), p(-2, -1, 180), transposed: false);
      expectForm(p(2.5, 0.75, 45), p(2.5, 0.75, 45), transposed: false);
      expectForm(p(-2), p(-2), transposed: false);
      expectForm(p(0, -1, 90), p(0, -1, 90), transposed: false);
      expectForm(p(null, -1, 90), p(null, -1, 90), transposed: false);
      expectForm(const EyePower(), const EyePower(), transposed: false);
    });

    test('ADD never changes', () {
      expectForm(p(2, -1, 90, 2.25), p(1, 1, 180, 2.25), transposed: true);
    });

    test('cross means the two principal powers straddle zero, not that the signs differ', () {
      expect(Optics.isCross(p(2, -1, 90)), isFalse);
      expect(Optics.isCross(p(1, -1, 90)), isFalse, reason: 'one meridian is zero: a plain cylinder');
      expect(Optics.isCross(p(1, -2.5, 90)), isTrue);
      expect(Optics.isCross(p(-0.25, 0.5, 90)), isTrue);
      expect(Optics.isCross(p(1)), isFalse);
    });
  });

  group('The lens order message', () {
    test('both eyes alike are one pair', () {
      final m = lensOrderMessage(orderNo: 'INV-0007', lenses: ['Blue-cut lens'], right: p(2, -1, 90), left: p(2, -1, 90));
      expect(m, 'Lens order · INV-0007\nBlue-cut lens\n\nBoth eyes: +1.00 / +1.00 × 180 (1 pair)');
    });

    test('different eyes get a line each, in stock form, with the ADD', () {
      final m = lensOrderMessage(
        orderNo: 'INV-0002',
        lenses: ['Progressive blue-cut lens'],
        right: p(1.25, -0.5, 90, 2.25),
        left: p(1.5, -0.75, 80, 2.25),
      );
      expect(
        m,
        'Lens order · INV-0002\nProgressive blue-cut lens\n\n'
        'R: +0.75 / +0.50 × 180  Add +2.25\n'
        'L: +0.75 / +0.75 × 170  Add +2.25',
      );
    });

    test('reading glasses are ordered at SPH + ADD, single vision', () {
      final m = lensOrderMessage(
        orderNo: 'INV-0002',
        lenses: const [],
        right: p(1.25, -0.5, 90, 2.25),
        left: p(1.5, -0.75, 80, 2.25),
        mode: LensOrderFor.reading,
      );
      expect(
        m,
        'Lens order · INV-0002\nLens\nSingle vision, for reading\n\n'
        'R: +3.00 / +0.50 × 180\n'
        'L: +3.00 / +0.75 × 170',
      );
    });

    test('distance only leaves the ADD out', () {
      final m = lensOrderMessage(
        orderNo: 'INV-1',
        lenses: const [],
        right: p(-2, -0.5, 180, 2),
        left: p(-2, -0.5, 180, 2),
        mode: LensOrderFor.distance,
      );
      expect(m, endsWith('Both eyes: -2.00 / -0.50 × 180 (1 pair)'));
    });

    test('an eye with no power is left out; a cross is marked', () {
      final m = lensOrderMessage(orderNo: 'INV-1', lenses: const [], right: p(-1, 3, 90), left: const EyePower());
      expect(m, endsWith('\n\nR: +2.00 / -3.00 × 180 (cross)'));
      expect(m, isNot(contains('L:')));
    });

    test('notes say where to fit a transposed lens and flag a cross', () {
      final notes = lensOrderNotes(p(2, -1, 90), p(1, -2.5, 90));
      expect(notes, [
        'Right: ordered transposed. Fit it at 180°, not 90°. It is the same lens.',
        'Left: cross power, one direction plus and the other minus. Suppliers often make it to order.',
      ]);
      expect(lensOrderNotes(p(-2, -1, 180), p(-2)), isEmpty);
    });

    test('the order page line appears only when the lenses go in another form', () {
      expect(lensOrderNote(p(-2, -0.75, 180), p(-2.25, -0.5, 170)), isNull);
      expect(lensOrderNote(p(1.25, -0.5, 90), p(-2)), 'R orders as +0.75 / +0.50 × 180, fit at 180°');
      // With an ADD the page can't know the lens; here every lens goes transposed at 180.
      expect(lensOrderNote(p(1.25, -0.5, 90, 2.25), p(-2)), 'R goes transposed, fit at 180°');
    });
  });

  group('On the order page (FR-ORD-18)', () {
    Future<void> open(WidgetTester tester, String path) async {
      final router = await pumpOptiBook(tester);
      await tester.pumpAndSettle();
      router.push(path);
      await tester.pumpAndSettle();
    }

    Future<void> scrollTo(WidgetTester tester, Finder f) async {
      await tester.dragUntilVisible(f, find.byType(Scrollable).first, const Offset(0, -200));
      await tester.pumpAndSettle();
    }

    // Ramesh's INV-0002 is in the lab: R +1.25 / -0.50 × 90, L +1.50 / -0.75 × 80, ADD +2.25.
    testWidgets('an order in the lab says how its lenses are ordered, and the sheet copies the message', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

      await open(tester, '/bills/b2');
      await scrollTo(tester, find.text('Order lenses'));
      expect(find.textContaining('R goes transposed, fit at 180°'), findsOneWidget);

      await tester.tap(find.text('Order lenses'));
      await tester.pumpAndSettle();
      expect(find.text('With ADD'), findsOneWidget, reason: 'the power has an ADD, so the sheet asks what the lenses are for');
      expect(find.textContaining('R: +0.75 / +0.50 × 180  Add +2.25'), findsOneWidget);
      expect(find.textContaining('Fit it at 180°, not 90°'), findsOneWidget);

      await tester.tap(find.text('Reading'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Single vision, for reading'), findsOneWidget);

      await tester.ensureVisible(find.text('Copy'));
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copied, startsWith('Lens order · INV-0002\nProgressive blue-cut lens\nSingle vision, for reading'));
      expect(copied, isNot(contains('Ramesh')), reason: 'nothing about the customer goes to the supplier');
      expect(find.text('Lens order copied'), findsOneWidget);
    });

    // Priya's INV-0003 is ready: -2.00 / -0.75 × 180 and -2.25 / -0.50 × 170, already same sign.
    testWidgets('a power already in stock form has no note', (tester) async {
      await open(tester, '/bills/b3');
      await scrollTo(tester, find.text('Order lenses'));
      expect(find.textContaining('orders as'), findsNothing);
    });

    // Anita's INV-0001 was delivered a year ago.
    testWidgets('a delivered order has no Order lenses button', (tester) async {
      await open(tester, '/bills/b1');
      await scrollTo(tester, find.text('Metal frame'));
      expect(find.text('Order lenses'), findsNothing);
    });
  });

  group('In the power calculator (FR-CALC-04)', () {
    Future<void> type(WidgetTester tester, String box, List<String> keys, {bool plus = false}) async {
      await tester.tap(find.bySemanticsLabel(RegExp('^$box')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Number pad'));
      await tester.pumpAndSettle();
      // The pad starts on the other eye's sign (T-003): switch only if it shows the other one.
      final wrongSign = find.text(plus ? '− / +' : '+ / −');
      if (wrongSign.evaluate().isNotEmpty) {
        await tester.tap(wrongSign);
        await tester.pump();
      }
      for (final k in keys) {
        await tester.tap(find.text(k).last);
        await tester.pump();
      }
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the supplier form and where to fit a transposed lens', (tester) async {
      final router = await pumpOptiBook(tester);
      await tester.pumpAndSettle();
      router.push('/calculator');
      await tester.pumpAndSettle();

      await type(tester, 'Right SPH', ['2', '0', '0'], plus: true);
      await type(tester, 'Right CYL', ['1', '0', '0']);
      await tester.tap(find.bySemanticsLabel(RegExp('^Right axis')));
      await tester.pumpAndSettle();
      // The axis picker (T-005): a quick pick sets the dial, Use picks it.
      await tester.ensureVisible(find.bySemanticsLabel('90°'));
      await tester.tap(find.bySemanticsLabel('90°'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use 90°'));
      await tester.pumpAndSettle();

      final card = find.text('ORDER FROM SUPPLIER AS');
      await tester.dragUntilVisible(card, find.byType(Scrollable).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.textContaining('Fit it at 180°, not 90°'),
        find.byType(Scrollable).first,
        const Offset(0, -100),
      );
      expect(find.textContaining('Fit it at 180°, not 90°'), findsOneWidget);
    });
  });
}
