import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/data/models/lens.dart';
import 'package:optibook/data/models/prescription.dart';

import 'support/test_app.dart';

void main() {
  group('a lens spec', () {
    test('reads as it does on a bill', () {
      const lens = LensSpec(
        design: LensDesign.progressive,
        material: LensMaterial.index156,
        coatings: {LensCoating.blueCut, LensCoating.antiReflection},
        brand: 'Kodak',
      );
      expect(lens.complete, isTrue);
      expect(lens.title, 'Progressive · 1.56 · ARC + Blue-cut', reason: 'coatings in a fixed order');
      expect(lens.priceName, 'Progressive · 1.56 · ARC + Blue-cut · Kodak');
      expect(lens.details, 'Kodak · pair');
    });

    test('one side costs half a pair', () {
      const lens = LensSpec(design: LensDesign.singleVision, material: LensMaterial.cr39, side: LensSide.right);
      expect(lens.priceShare, 0.5);
      expect(lens.details, 'right only');
    });

    test('needs a design and a material', () {
      expect(const LensSpec(design: LensDesign.kryptok).complete, isFalse);
    });
  });

  group('lens advice from the power', () {
    test('an ADD points to bifocals or progressives', () {
      const r = EyePower(sph: -3, cyl: -0.75, axis: 180, add: 2);
      expect(LensAdvice.design(r, const EyePower()), contains('KT, D-bifocal or Progressive'));
      expect(LensAdvice.design(const EyePower(sph: -1), const EyePower()), contains('single vision'));
    });

    test('stronger powers point to thinner materials', () {
      expect(LensAdvice.material(const EyePower(sph: -3, cyl: -0.75), const EyePower()), contains('1.56'));
      expect(LensAdvice.material(const EyePower(sph: -7), const EyePower()), contains('1.67'));
      expect(LensAdvice.strongest(const EyePower(sph: -5, cyl: -2), const EyePower()), 7, reason: 'SPH + CYL');
    });
  });

  testWidgets('the calculator names a lens and starts an order with it', (tester) async {
    final router = await pumpOptiBook(tester);
    await tester.pumpAndSettle();
    router.push('/calculator');
    await tester.pumpAndSettle();

    final list = find.byType(Scrollable).last; // the page on top
    for (final chip in ['Progressive', '1.56']) {
      await tester.scrollUntilVisible(find.text(chip), 200, scrollable: list);
      await tester.ensureVisible(find.text(chip));
      await tester.pumpAndSettle();
      await tester.tap(find.text(chip));
      await tester.pumpAndSettle();
    }
    await tester.scrollUntilVisible(find.text('Progressive · 1.56'), 200, scrollable: list);
    expect(find.text('Not in your price list yet'), findsOneWidget);

    await tester.tap(find.text('Start an order'));
    await tester.pumpAndSettle();
    expect(find.text('New order'), findsOneWidget);
    await tester.dragUntilVisible(find.text('Progressive · 1.56'), find.byType(CustomScrollView).last, const Offset(0, -300));
    expect(find.text('Progressive · 1.56'), findsOneWidget, reason: 'the lens is the order’s first item');
  });
}
