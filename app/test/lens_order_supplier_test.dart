// T-002 QA: ordering lenses from a supplier in stock form (BR-RX-07, FR-CALC-04,
// FR-ORD-18). Adds to the developer's lens_order_test.dart.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/core/optics.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/models/prescription.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/data/repositories/memory_repositories.dart';
import 'package:optibook/features/orders/lens_order.dart';
import 'package:optibook/widgets/power_grid.dart';

import 'support/test_app.dart';

EyePower p(double? sph, [double? cyl, int? axis, double? add]) => EyePower(sph: sph, cyl: cyl, axis: axis, add: add);

const _launcher = MethodChannel('plugins.flutter.io/url_launcher');

void main() {
  group('AC2: the supplier-form rule', () {
    void expectForm(EyePower written, EyePower ordered, {required bool transposed, bool cross = false}) {
      final s = Optics.supplierForm(written);
      expect(
        [s.power.sph, s.power.cyl, s.power.axis, s.power.add],
        [ordered.sph, ordered.cyl, ordered.axis, ordered.add],
      );
      expect(s.transposed, transposed, reason: 'transposed');
      expect(s.cross, cross, reason: 'cross');
    }

    test('every example in AC2', () {
      expectForm(p(2, -1, 90), p(1, 1, 180), transposed: true);
      expectForm(p(1, -1, 90), p(0, 1, 180), transposed: true);
      expectForm(p(1, -2.5, 90), p(1, -2.5, 90), transposed: false, cross: true);
      expectForm(p(-1, 3, 90), p(2, -3, 180), transposed: true, cross: true);
      expectForm(p(-2, -1, 180), p(-2, -1, 180), transposed: false);
      expectForm(p(-2), p(-2), transposed: false);
      // Axis: 180 -> 90, 90 -> 180, 10 -> 100, 100 -> 10.
      expect(Optics.supplierForm(p(2, -1, 180)).power.axis, 90);
      expect(Optics.supplierForm(p(2, -1, 90)).power.axis, 180);
      expect(Optics.supplierForm(p(2, -1, 10)).power.axis, 100);
      expect(Optics.supplierForm(p(2, -1, 100)).power.axis, 10);
      // ADD kept, for a transposed, a cross and an unchanged power.
      expect(Optics.supplierForm(p(2, -1, 90, 2.5)).power.add, 2.5);
      expect(Optics.supplierForm(p(-1, 3, 90, 1.75)).power.add, 1.75);
      expect(Optics.supplierForm(p(-2, -1, 180, 3.5)).power.add, 3.5);
    });

    test('a transposed plano SPH is a true zero', () {
      final s = Optics.supplierForm(p(1, -1, 90)).power;
      expect(Optics.power(s.sph), '0.00');
      expect(s.sph!.isNegative, isFalse);
    });

    test('a transposed power with no axis keeps no axis', () {
      final s = Optics.supplierForm(p(2, -1));
      expect([s.power.sph, s.power.cyl, s.power.axis], [1, 1, null]);
      expect(s.transposed, isTrue);
    });

    test('every SPH x CYL x axis on the pickers: same lens, same-sign or cross in minus form', () {
      final axes = <int?>[null, 1, 10, 45, 90, 100, 135, 179, 180];
      var checked = 0;
      for (final sph in Optics.sphValues) {
        for (final cyl in Optics.cylValues) {
          for (final axis in axes) {
            final written = EyePower(sph: sph, cyl: cyl, axis: axis, add: 2.0);
            final s = Optics.supplierForm(written);
            final o = s.power;
            final why = '$sph / $cyl x $axis -> ${o.sph} / ${o.cyl} x ${o.axis}';
            // The same lens: the two principal powers are unchanged.
            List<double> meridians(EyePower e) =>
                [(e.sph ?? 0), (e.sph ?? 0) + (e.cyl ?? 0)].map((v) => (v * 4).round() / 4).toList()..sort();
            expect(meridians(o), meridians(written), reason: why);
            expect(o.add, 2.0, reason: why);
            // Quarter steps and in the picker ranges.
            for (final v in [o.sph ?? 0, o.cyl ?? 0]) {
              expect((v * 4 - (v * 4).round()).abs() < 1e-9, isTrue, reason: why);
            }
            expect((o.cyl ?? 0).abs() <= 6, isTrue, reason: why);
            if (s.cross) {
              expect(Optics.isCross(written), isTrue, reason: why);
              expect(o.cyl! < 0, isTrue, reason: 'a cross goes in minus-cylinder form: $why');
            } else {
              expect((o.sph ?? 0) * (o.cyl ?? 0) >= 0, isTrue, reason: 'same sign: $why');
            }
            if (s.transposed) {
              expect(o.cyl, closeTo(-cyl, 1e-9), reason: why);
              if (axis != null) {
                expect(o.axis, Optics.normaliseAxis(axis + 90), reason: why);
              }
            } else {
              expect([o.sph, o.cyl, o.axis], [sph, cyl, axis], reason: why);
            }
            if (o.axis != null) expect(o.axis, inInclusiveRange(1, 180), reason: why);
            checked++;
          }
        }
      }
      expect(checked, Optics.sphValues.length * Optics.cylValues.length * axes.length);
    });
  });

  group('AC4: the message', () {
    test('Both eyes (1 pair) only when the two supplier forms are identical', () {
      final same = lensOrderMessage(orderNo: 'INV-1', lenses: const [], right: p(-1, 3, 90), left: p(-1, 3, 90));
      expect(same, endsWith('Both eyes: +2.00 / -3.00 × 180 (cross) (1 pair)'));

      // Same SPH/CYL, different axis: two lines.
      final axes = lensOrderMessage(orderNo: 'INV-1', lenses: const [], right: p(-1, -1, 90), left: p(-1, -1, 80));
      expect(axes, contains('R: -1.00 / -1.00 × 90'));
      expect(axes, contains('L: -1.00 / -1.00 × 80'));
      expect(axes, isNot(contains('Both eyes')));

      // Written differently but the same stock lens: one pair.
      final transposedSame = lensOrderMessage(
        orderNo: 'INV-1',
        lenses: const [],
        right: p(2, -1, 90),
        left: p(1, 1, 180),
      );
      expect(transposedSame, endsWith('Both eyes: +1.00 / +1.00 × 180 (1 pair)'));

      // Different ADDs: two lines.
      final adds = lensOrderMessage(
        orderNo: 'INV-1',
        lenses: const [],
        right: p(-1, null, null, 2),
        left: p(-1, null, null, 2.25),
      );
      expect(adds, contains('R: -1.00  Add +2.00'));
      expect(adds, contains('L: -1.00  Add +2.25'));
    });

    test('an eye with no power is left out; a plano sphere and a cylinder alone are written out', () {
      final left = lensOrderMessage(orderNo: 'INV-1', lenses: const [], right: const EyePower(), left: p(0));
      expect(left, endsWith('\n\nL: Plano'));
      expect(left, isNot(contains('R:')));

      final cylOnly = lensOrderMessage(
        orderNo: 'INV-1',
        lenses: const [],
        right: p(null, -0.5, 180),
        left: const EyePower(),
      );
      expect(cylOnly, endsWith('\n\nR: 0.00 / -0.50 × 180'));
    });

    test('lens names in any script and length go as written, one per line', () {
      const hindi = 'प्रोग्रेसिव ब्लू-कट लेंस';
      final long = 'Lens ${'x' * 300}';
      final m = lensOrderMessage(orderNo: 'INV-0042', lenses: [hindi, long], right: p(-1), left: p(-1));
      expect(m.split('\n'), ['Lens order · INV-0042', hindi, long, '', 'Both eyes: -1.00 (1 pair)']);
    });
  });

  test('a vision-only prescription gives a message with no power line (T-002 QA-2 evidence)', () {
    final m = lensOrderMessage(
      orderNo: 'INV-0003',
      lenses: const ['Anti-glare lens'],
      right: const EyePower(va: '6/6'),
      left: const EyePower(va: '6/9'),
    );
    expect(m, 'Lens order · INV-0003\nAnti-glare lens\n');
  });

  group('AC3: the order-page note and Reading lenses (T-002 QA-1, P2)', () {
    // What the order page shows today, for the two prescriptions the review found.
    // Fixed after review: with an ADD the note covers distance and Reading lenses.
    test('when distance and Reading lenses go in different forms, the note says it depends', () {
      expect(lensOrderNote(p(-1, 0.5, 90, 2), const EyePower()), 'R: the fit axis depends on the lens, see Order lenses');
      expect(lensOrderNote(p(-1, -0.5, 90, 2), const EyePower()), 'R: the fit axis depends on the lens, see Order lenses');
      expect(lensOrderNote(p(-1, -0.5, 90), const EyePower()), isNull, reason: 'no ADD: distance only, as written');
      // ...while Reading lenses for the same prescriptions go as:
      expect(
        lensOrderMessage(
          orderNo: 'X',
          lenses: const [],
          right: p(-1, 0.5, 90, 2),
          left: const EyePower(),
          mode: LensOrderFor.reading,
        ),
        endsWith('R: +1.00 / +0.50 × 90'),
      );
      expect(
        lensOrderMessage(
          orderNo: 'X',
          lenses: const [],
          right: p(-1, -0.5, 90, 2),
          left: const EyePower(),
          mode: LensOrderFor.reading,
        ),
        endsWith('R: +0.50 / +0.50 × 180'),
      );
    });

    test(
      'with an ADD, the note never gives a fit axis that contradicts the Reading lens, and flags a transposed Reading lens',
      () {
        // R -1.00 / +0.50 x 90 ADD +2.00: Reading lens goes at 90 as written, so an
        // unqualified "fit at 180°" is wrong for it.
        final a = lensOrderNote(p(-1, 0.5, 90, 2), const EyePower());
        expect(a, anyOf(isNull, isNot(contains('fit at 180°'))), reason: 'unqualified fit axis is 90° off for Reading');
        // R -1.00 / -0.50 x 90 ADD +2.00: Reading lens goes transposed (+0.50 / +0.50 x 180).
        final b = lensOrderNote(p(-1, -0.5, 90, 2), const EyePower());
        expect(b, isNotNull, reason: 'a transposed Reading lens needs a note');
      },
    );
  });

  group('AC5: what the lenses are for', () {
    test('reading on an eye without ADD uses its distance power; an ADD-only eye reads at the ADD', () {
      final m = lensOrderMessage(
        orderNo: 'INV-1',
        lenses: const [],
        right: p(-1, null, null, 2),
        left: p(-1.5),
        mode: LensOrderFor.reading,
      );
      expect(m, contains('R: +1.00\n'));
      expect(m, endsWith('L: -1.50'));
      expect(m, isNot(contains('Add')));

      final addOnly = lensOrderMessage(
        orderNo: 'INV-1',
        lenses: const [],
        right: p(null, null, null, 2.5),
        left: p(null, null, null, 2.5),
        mode: LensOrderFor.reading,
      );
      expect(addOnly, endsWith('Both eyes: +2.50 (1 pair)'));
    });

    test('reading power goes into supplier form after adding the ADD', () {
      // -2.00 / +1.00 x 90, ADD +2.50: reading +0.50 / +1.00 x 90 (same sign, as written);
      // distance -2.00 / +1.00 x 90 transposes to -1.00 / -1.00 x 180.
      final reading = lensOrderMessage(
        orderNo: 'INV-1',
        lenses: const [],
        right: p(-2, 1, 90, 2.5),
        left: const EyePower(),
        mode: LensOrderFor.reading,
      );
      expect(reading, endsWith('R: +0.50 / +1.00 × 90'));
      final distance = lensOrderMessage(
        orderNo: 'INV-1',
        lenses: const [],
        right: p(-2, 1, 90, 2.5),
        left: const EyePower(),
        mode: LensOrderFor.distance,
      );
      expect(distance, endsWith('R: -1.00 / -1.00 × 180'));
      final notes = lensOrderNotes(p(-2, 1, 90, 2.5), const EyePower(), LensOrderFor.reading);
      expect(notes, isEmpty, reason: 'the reading lens goes as written');
    });
  });

  group('On the order page', () {
    late MemoryDatabase db;
    String? launched;
    var launchOk = true;
    String? copied;

    Future<void> open(WidgetTester tester, String path) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_launcher, (call) async {
        if (call.method == 'launch') {
          launched = (call.arguments as Map)['url'] as String;
          return launchOk;
        }
        if (call.method == 'canLaunch') return true;
        return null;
      });
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_launcher, null);
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      final router = await pumpOptiBook(tester, overrides: [memoryDatabaseProvider.overrideWithValue(db)]);
      await tester.pumpAndSettle();
      router.push(path);
      await tester.pumpAndSettle();
    }

    Future<void> scrollTo(WidgetTester tester, Finder f) async {
      await tester.dragUntilVisible(f, find.byType(Scrollable).first, const Offset(0, -200));
      await tester.pumpAndSettle();
    }

    String sheetMessage(WidgetTester tester) => tester.widget<SelectableText>(find.byType(SelectableText)).data!;

    setUp(() {
      db = MemoryDatabase();
      seedDemoData(db);
      launched = null;
      launchOk = true;
      copied = null;
    });

    // b5 is Ordered, b2 In lab, b3 Ready, b1 Delivered (demo data).
    for (final (id, rxNo, status, shows) in [
      ('b5', 'RX-0005', 'Ordered', true),
      ('b2', 'RX-0002', 'In lab', true),
      ('b3', 'RX-0003', 'Ready', true),
      ('b1', 'RX-0001', 'Delivered', false),
    ]) {
      testWidgets('AC3: $status order ${shows ? 'shows' : 'has no'} Order lenses', (tester) async {
        await open(tester, '/bills/$id');
        await scrollTo(tester, find.text(rxNo));
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
        await tester.pumpAndSettle();
        expect(find.text('Order lenses'), shows ? findsOneWidget : findsNothing);
      });
    }

    testWidgets('AC3: a delivered order still shows how its lenses were ordered (note), without the button', (
      tester,
    ) async {
      db.bills.put(db.bills['b2']!.copyWith(status: OrderStatus.delivered));
      await open(tester, '/bills/b2');
      await scrollTo(tester, find.text('RX-0002'));
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      // rx2 has an ADD: distance and Reading lenses both go transposed at 180 (fixed after review).
      expect(find.textContaining('R goes transposed, fit at 180°'), findsOneWidget);
      expect(find.text('Order lenses'), findsNothing);
    });

    testWidgets('AC3: a cross power gets a note on the order page', (tester) async {
      db.prescriptions.put(db.prescriptions['rx3']!.copyWith(right: p(-1, 3, 90), left: p(1, -2.5, 90)));
      await open(tester, '/bills/b3');
      await scrollTo(tester, find.text('Order lenses'));
      expect(find.textContaining('R orders as +2.00 / -3.00 × 180, fit at 180°'), findsOneWidget);
      expect(find.textContaining('L is a cross power'), findsOneWidget);
    });

    testWidgets('AC3 (review fix): with an ADD, the page note gives no wrong axis and the sheet gives the Reading fit axis', (
      tester,
    ) async {
      // The common myope from the review: -1.00 / -0.50 x 90, ADD +2.00. With ADD and
      // Distance go as written; Reading (+1.00 / -0.50 x 90) goes transposed, fit at 180.
      db.prescriptions.put(db.prescriptions['rx3']!.copyWith(right: p(-1, -0.5, 90, 2), left: p(-2)));
      await open(tester, '/bills/b3');
      await scrollTo(tester, find.text('Order lenses'));
      expect(find.textContaining('R: the fit axis depends on the lens, see Order lenses'), findsOneWidget);
      expect(find.textContaining('fit at'), findsNothing, reason: 'no single fit axis holds for every lens');

      await tester.tap(find.text('Order lenses'));
      await tester.pumpAndSettle();
      expect(find.text('With ADD'), findsOneWidget);
      expect(sheetMessage(tester), endsWith('R: -1.00 / -0.50 × 90  Add +2.00\nL: -2.00'));
      expect(find.textContaining('Fit it at'), findsNothing);

      await tester.tap(find.text('Reading'));
      await tester.pumpAndSettle();
      expect(sheetMessage(tester), endsWith('R: +0.50 / +0.50 × 180\nL: -2.00'));
      expect(find.textContaining('Right: ordered transposed. Fit it at 180°, not 90°.'), findsOneWidget);
    });

    testWidgets(
      'AC3: a prescription with no power (vision only) has no Order lenses button',
      (tester) async {
        db.prescriptions.put(
          db.prescriptions['rx3']!.copyWith(
            right: const EyePower(va: '6/6'),
            left: const EyePower(va: '6/9'),
          ),
        );
        await open(tester, '/bills/b3');
        await scrollTo(tester, find.text('RX-0003'));
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
        await tester.pumpAndSettle();
        expect(
          find.text('Order lenses'),
          findsNothing,
          reason: 'only vision was recorded: there is no power to order, the message would hold no lens line',
        );
      },
    );

    testWidgets('AC4: the sheet message has the order number, lens items only, no prices, no customer', (tester) async {
      await open(tester, '/bills/b3'); // Priya, Ready: Acetate frame, Anti-glare lens, Eye test.
      await scrollTo(tester, find.text('Order lenses'));
      await tester.tap(find.text('Order lenses'));
      await tester.pumpAndSettle();
      final m = sheetMessage(tester);
      expect(m.split('\n'), [
        'Lens order · INV-0003',
        'Anti-glare lens',
        '',
        'R: -2.00 / -0.75 × 180',
        'L: -2.25 / -0.50 × 170',
      ]);
      expect(find.text('With ADD'), findsNothing, reason: 'no ADD: no choice of what the lenses are for');
      for (final leak in ['Priya', 'Sharma', '9812345678', '₹', '800', '1800', '1,800', 'Acetate', 'Eye test']) {
        expect(m, isNot(contains(leak)), reason: leak);
      }
    });

    testWidgets('AC4: an order with no Lens item says "Lens"', (tester) async {
      db.bills.put(db.bills['b3']!.copyWith(items: const [BillItem(name: 'Acetate frame', rate: 1800)]));
      await open(tester, '/bills/b3');
      await scrollTo(tester, find.text('Order lenses'));
      await tester.tap(find.text('Order lenses'));
      await tester.pumpAndSettle();
      expect(sheetMessage(tester).split('\n')[1], 'Lens');
    });

    testWidgets('AC5: With ADD is the default; Reading and Distance change the message', (tester) async {
      await open(tester, '/bills/b5'); // Sunita, Ordered: R +2.50 ADD +2.75, L +2.75 ADD +2.75.
      await scrollTo(tester, find.text('Order lenses'));
      await tester.tap(find.text('Order lenses'));
      await tester.pumpAndSettle();
      expect(find.text('With ADD'), findsOneWidget);
      expect(find.text('Reading'), findsOneWidget);
      expect(find.text('Distance'), findsOneWidget);
      expect(sheetMessage(tester), endsWith('R: +2.50  Add +2.75\nL: +2.75  Add +2.75'));

      await tester.tap(find.text('Reading'));
      await tester.pumpAndSettle();
      expect(
        sheetMessage(tester),
        'Lens order · INV-0005\nBifocal lens\nSingle vision, for reading\n\nR: +5.25\nL: +5.50',
      );

      await tester.tap(find.text('Distance'));
      await tester.pumpAndSettle();
      expect(sheetMessage(tester), 'Lens order · INV-0005\nBifocal lens\n\nR: +2.50\nL: +2.75');
    });

    testWidgets('AC6: Send on WhatsApp opens wa.me with the message and no number', (tester) async {
      await open(tester, '/bills/b2');
      await scrollTo(tester, find.text('Order lenses'));
      await tester.tap(find.text('Order lenses'));
      await tester.pumpAndSettle();
      final m = sheetMessage(tester);
      await tester.ensureVisible(find.text('Send on WhatsApp'));
      await tester.tap(find.text('Send on WhatsApp'));
      await tester.pumpAndSettle();
      expect(launched, isNotNull);
      final uri = Uri.parse(launched!);
      expect(uri.host, 'wa.me');
      expect(uri.path, anyOf('', '/'), reason: 'no phone number: WhatsApp asks for the chat');
      expect(uri.queryParameters['text'], m);
      expect(find.textContaining('Could not open WhatsApp'), findsNothing);
    });

    testWidgets('AC6: when WhatsApp cannot open, a message says so and Copy still works', (tester) async {
      launchOk = false;
      await open(tester, '/bills/b2');
      await scrollTo(tester, find.text('Order lenses'));
      await tester.tap(find.text('Order lenses'));
      await tester.pumpAndSettle();
      final m = sheetMessage(tester);
      await tester.ensureVisible(find.text('Send on WhatsApp'));
      await tester.tap(find.text('Send on WhatsApp'));
      await tester.pumpAndSettle();
      expect(find.text('Could not open WhatsApp. Use Copy instead.'), findsOneWidget);

      await tester.ensureVisible(find.text('Copy'));
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(copied, m);
      expect(find.text('Lens order copied'), findsOneWidget);
    });

    testWidgets('AC6: a Hindi lens name reaches WhatsApp intact', (tester) async {
      const hindi = 'प्रोग्रेसिव लेंस';
      db.bills.put(
        db.bills['b2']!.copyWith(
          items: const [BillItem(name: hindi, category: ItemCategory.lens, rate: 1)],
        ),
      );
      await open(tester, '/bills/b2');
      await scrollTo(tester, find.text('Order lenses'));
      await tester.tap(find.text('Order lenses'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Send on WhatsApp'));
      await tester.tap(find.text('Send on WhatsApp'));
      await tester.pumpAndSettle();
      expect(Uri.parse(launched!).queryParameters['text']!.split('\n')[1], hindi);
    });

    testWidgets('AC7: nothing is saved: the order and the prescription stay as they were', (tester) async {
      final billBefore = db.bills['b2']!.toMap();
      final rxBefore = db.prescriptions['rx2']!.toMap();
      final counts = [db.bills.values.length, db.prescriptions.values.length, db.customers.values.length];
      await open(tester, '/bills/b2');
      await scrollTo(tester, find.text('Order lenses'));
      await tester.tap(find.text('Order lenses'));
      await tester.pumpAndSettle();
      for (final mode in ['Reading', 'Distance', 'With ADD']) {
        await tester.tap(find.text(mode));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text('Send on WhatsApp'));
      await tester.tap(find.text('Send on WhatsApp'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Copy'));
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(db.bills['b2']!.toMap(), billBefore);
      expect(db.prescriptions['rx2']!.toMap(), rxBefore);
      expect([db.bills.values.length, db.prescriptions.values.length, db.customers.values.length], counts);
    });
  });

  group('AC1: in the power calculator', () {
    Future<void> type(WidgetTester tester, String box, List<String> keys, {bool plus = false}) async {
      await tester.tap(find.bySemanticsLabel(RegExp('^$box')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Number pad'));
      await tester.pumpAndSettle();
      if (plus) {
        await tester.tap(find.text('− / +'));
        await tester.pump();
      }
      for (final k in keys) {
        await tester.tap(find.text(k).last);
        await tester.pump();
      }
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
    }

    /// Picks an axis. Works with today's picker (one tap on the value) and with the
    /// T-005 dial picker (the value sets the dial, then "Use N°" picks it).
    Future<void> axis(WidgetTester tester, String eye, String value) async {
      await tester.tap(find.bySemanticsLabel(RegExp('^$eye axis')));
      await tester.pumpAndSettle();
      final asText = find.text(value);
      // .last: the picker is on top; the other eye's axis cell may show the same value.
      await tester.tap(asText.evaluate().isNotEmpty ? asText.last : find.bySemanticsLabel(value).last);
      await tester.pumpAndSettle();
      final use = find.text('Use $value');
      if (use.evaluate().isNotEmpty) {
        await tester.tap(use);
        await tester.pumpAndSettle();
      }
    }

    Future<void> openCalculator(WidgetTester tester) async {
      final router = await pumpOptiBook(tester);
      await tester.pumpAndSettle();
      router.push('/calculator');
      await tester.pumpAndSettle();
    }

    Future<void> scrollTo(WidgetTester tester, Finder f) async {
      await tester.dragUntilVisible(f, find.byType(Scrollable).first, const Offset(0, -100));
      await tester.pumpAndSettle();
    }

    testWidgets('no CYL in either eye: no supplier card', (tester) async {
      await openCalculator(tester);
      await type(tester, 'Right SPH', ['2', '0', '0']);
      await type(tester, 'Left SPH', ['1', '5', '0']);
      await scrollTo(tester, find.textContaining('SPHERICAL EQUIVALENT'));
      expect(find.text('ORDER FROM SUPPLIER AS'), findsNothing);
      expect(find.text('TRANSPOSED'), findsNothing);
    });

    testWidgets('a same-sign power: the card says it goes as written, and comes before Transposed', (tester) async {
      await openCalculator(tester);
      await type(tester, 'Right SPH', ['2', '0', '0']);
      await type(tester, 'Right CYL', ['0', '5', '0']);
      await axis(tester, 'Right', '90°');
      await scrollTo(tester, find.text('Goes as written: no change needed.'));
      expect(find.text('Goes as written: no change needed.'), findsOneWidget);
      await scrollTo(tester, find.text('TRANSPOSED'));
      final card = tester.getTopLeft(find.text('ORDER FROM SUPPLIER AS'));
      final transposed = tester.getTopLeft(find.text('TRANSPOSED'));
      expect(card.dy, lessThan(transposed.dy), reason: 'first among the results');
    });

    testWidgets('a cross power: the card shows it in minus-cylinder form and says it is a cross', (tester) async {
      await openCalculator(tester);
      // Left -1.00 / +3.00 x 90 -> +2.00 / -3.00 x 180, cross.
      await type(tester, 'Left SPH', ['1', '0', '0']);
      await type(tester, 'Left CYL', ['3', '0', '0'], plus: true);
      await axis(tester, 'Left', '90°');
      await scrollTo(tester, find.textContaining('Left: cross power'));
      expect(find.textContaining('Left: cross power'), findsOneWidget);
      expect(find.textContaining('Left: ordered transposed. Fit it at 180°, not 90°.'), findsOneWidget);
      expect(find.textContaining('Right:'), findsNothing);
    });

    testWidgets('the card shows both eyes in supplier form, not the Transposed card\'s form', (tester) async {
      await openCalculator(tester);
      // Right +2.00 / -1.00 x 90 -> +1.00 / +1.00 x 180 (transposed).
      await type(tester, 'Right SPH', ['2', '0', '0'], plus: true);
      await type(tester, 'Right CYL', ['1', '0', '0']);
      await axis(tester, 'Right', '90°');
      // Left +1.00 / -2.50 x 90: a cross, already in minus-cylinder form, so as written
      // (the Transposed card shows -1.50 / +2.50 x 180 for it).
      await type(tester, 'Left SPH', ['1', '0', '0'], plus: true);
      await type(tester, 'Left CYL', ['2', '5', '0']);
      await axis(tester, 'Left', '90°');
      await scrollTo(tester, find.text('ORDER FROM SUPPLIER AS'));

      final card = find.byKey(const ValueKey('Order from supplier as'));
      final table = tester.widget<PowerTable>(find.descendant(of: card, matching: find.byType(PowerTable)));
      expect([table.right.sph, table.right.cyl, table.right.axis], [1, 1, 180]);
      expect([table.left.sph, table.left.cyl, table.left.axis], [1, -2.5, 90]);
      expect(find.descendant(of: card, matching: find.text('-2.50')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('+2.50')), findsNothing);

      await scrollTo(tester, find.textContaining('Left: cross power'));
      expect(find.textContaining('Right: ordered transposed. Fit it at 180°, not 90°.'), findsOneWidget);
      expect(find.textContaining('Left: cross power'), findsOneWidget);
      expect(find.textContaining('Left: ordered transposed'), findsNothing);

      final transposedCard = find.byKey(const ValueKey('Transposed'));
      await scrollTo(tester, find.text('TRANSPOSED'));
      final t = tester.widget<PowerTable>(find.descendant(of: transposedCard, matching: find.byType(PowerTable)));
      expect([t.left.sph, t.left.cyl, t.left.axis], [-1.5, 2.5, 180]);
    });
  });

  group('after review (nits)', () {
    test('an offline temporary number is not sent to the supplier', () {
      final m = lensOrderMessage(orderNo: 'INV-T-7F3K', lenses: const ['Blue-cut lens'], right: p(-2), left: p(-2));
      expect(m, startsWith('Lens order\n'));
      expect(m, isNot(contains('INV-T')));
    });

    test('vision alone is not a lens to order', () {
      Prescription rx(EyePower r, EyePower l) => Prescription(
        id: 'r', rxNo: 'RX-1', customerId: 'c', customerName: 'A', customerMobile: '', date: DateTime(2026),
        right: r, left: l,
      );
      expect(hasLensPower(rx(const EyePower(va: '6/6'), const EyePower(va: '6/9'))), isFalse);
      expect(hasLensPower(rx(const EyePower(va: '6/6'), p(-1))), isTrue);
      expect(hasLensPower(rx(const EyePower(add: 2), const EyePower())), isTrue, reason: 'reading only');
    });
  });

  // QA of T-002 (P3): when the lens form depends on the lens, a cross power must still be named.
  test('a cross distance lens with an ADD is still named when the fit axis depends on the lens', () {
    // Distance -1.00 / +3.00 x 90 is a cross (orders +2.00 / -3.00 x 180); Reading +1.00 / +3.00 goes as written.
    expect(
      lensOrderNote(p(-1, 3, 90, 2), const EyePower()),
      'R: the fit axis depends on the lens, and it is a cross power for some lenses; see Order lenses',
    );
  });
}
