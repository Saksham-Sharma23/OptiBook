// T-001 QA: a cylinder written on its own ("R -0.50 DC x 180") is read as CYL
// and AXIS on a plano sphere. These add edge cases to the developer's group
// "Cylinder written alone" in b5_scan_rx_test.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/scan/rx_parser.dart';

/// Same layout helper as b5_scan_rx_test.dart: one word per whitespace run,
/// boxed by its line and character column.
List<OcrWord> slip(String text, {double charWidth = 10, double lineHeight = 40, double wordHeight = 24}) {
  final words = <OcrWord>[];
  final lines = text.split('\n');
  for (var y = 0; y < lines.length; y++) {
    for (final m in RegExp(r'\S+').allMatches(lines[y])) {
      words.add(OcrWord(
        m[0]!,
        left: m.start * charWidth,
        right: m.end * charWidth,
        top: y * lineHeight,
        bottom: y * lineHeight + wordHeight,
      ));
    }
  }
  return words;
}

void main() {
  group('AC1: both eyes, cylinder alone', () {
    test('values, highlights and nothing doubtful', () {
      final r = parseRx(slip('R -0.50 DC x 180  L -0.75 DC x 170'));
      expect([r.right.sph, r.right.cyl, r.right.axis], [0, -0.5, 180]);
      expect([r.left.sph, r.left.cyl, r.left.axis], [0, -0.75, 170]);
      expect(r.filled, {'right.sph', 'right.cyl', 'right.axis', 'left.sph', 'left.cyl', 'left.axis'});
      expect(r.powerCount, 6);
      expect(r.doubtful, isEmpty);
    });

    test('each eye on its own line', () {
      final r = parseRx(slip('''
R -0.50 DC x 180
L -0.75 DC x 170'''));
      expect([r.right.sph, r.right.cyl, r.right.axis], [0, -0.5, 180]);
      expect([r.left.sph, r.left.cyl, r.left.axis], [0, -0.75, 170]);
    });

    test('the SPH is a true zero (not -0.0)', () {
      final r = parseRx(slip('R -0.50 DC x 180'));
      expect(r.right.sph, 0);
      expect(r.right.sph!.isNegative, isFalse);
    });

    test('OCR variants: x sign, degree mark, unit glued to the number, dash minus', () {
      for (final s in [
        'R -0.50DC x 180',
        'R -0.50 DC × 180°',
        'R −0.50 DC X 180',
        'R -0.50 x180',
        'R - 0.50 DC x 180',
      ]) {
        final r = parseRx(slip(s));
        expect([r.right.sph, r.right.cyl, r.right.axis], [0, -0.5, 180], reason: s);
      }
    });

    test('BE / OU applies the cylinder to both eyes', () {
      final r = parseRx(slip('BE -0.50 DC x 180'));
      expect([r.right.sph, r.right.cyl, r.right.axis], [0, -0.5, 180]);
      expect([r.left.sph, r.left.cyl, r.left.axis], [0, -0.5, 180]);
    });

    test('an axis written as 0 becomes 180', () {
      final r = parseRx(slip('R -0.50 x 0'));
      // "x 0": 0 is not a positional axis but is labelled by "x".
      expect([r.right.sph, r.right.cyl, r.right.axis], [0, -0.5, 180]);
    });
  });

  group('AC2: plus cylinder with ADD', () {
    test('ADD and highlights', () {
      final r = parseRx(slip('R +1.50 x 45 ADD +2.50'));
      expect([r.right.sph, r.right.cyl, r.right.axis, r.right.add], [0, 1.5, 45, 2.5]);
      expect(r.filled, containsAll(['right.sph', 'right.cyl', 'right.axis', 'right.add']));
      expect(r.doubtful, isEmpty);
    });

    test('a shared ADD line below still reaches both eyes', () {
      final r = parseRx(slip('''
R +1.50 x 45
L -0.25 x 135
ADD +2.50'''));
      expect([r.right.sph, r.right.cyl, r.right.axis, r.right.add], [0, 1.5, 45, 2.5]);
      expect([r.left.sph, r.left.cyl, r.left.axis, r.left.add], [0, -0.25, 135, 2.5]);
    });
  });

  group('AC3: AXIS label', () {
    test('AXIS, AX and AXS work like x, on either eye', () {
      for (final label in ['AXIS', 'AX', 'AXS', 'Axis', 'AX.']) {
        final r = parseRx(slip('L -0.50 $label 90'));
        expect([r.left.sph, r.left.cyl, r.left.axis], [0, -0.5, 90], reason: label);
      }
    });
  });

  group('AC4: readings that stay as today', () {
    test('two powers with an axis', () {
      final r = parseRx(slip('R -1.00 / -0.50 x 90'));
      expect([r.right.sph, r.right.cyl, r.right.axis], [-1.0, -0.5, 90]);
      final noSlash = parseRx(slip('R -1.00 -0.50 x 90'));
      expect([noSlash.right.sph, noSlash.right.cyl, noSlash.right.axis], [-1.0, -0.5, 90]);
    });

    test('a sphere alone, with and without DS', () {
      for (final s in ['R -1.50 DS', 'R -1.50', 'R +0.50 DS ADD +2.00']) {
        final r = parseRx(slip(s));
        expect(r.right.cyl, isNull, reason: s);
        expect(r.right.axis, isNull, reason: s);
      }
    });

    test('plano written out', () {
      for (final s in ['R PL / -0.50 x 180', 'R PLANO -0.50 x 180', 'R 0.00 / -0.50 x 180']) {
        final r = parseRx(slip(s));
        expect([r.right.sph, r.right.cyl, r.right.axis], [0, -0.5, 180], reason: s);
      }
    });

    test('a labelled SPH keeps its value and its axis is dropped, as today', () {
      final r = parseRx(slip('R SPH -0.50 x 180'));
      expect([r.right.sph, r.right.cyl, r.right.axis], [-0.5, null, null]);
      expect(r.filled, isNot(contains('right.axis')));
      expect(r.filled, isNot(contains('right.cyl')));
    });

    test('a labelled CYL alone stays a CYL with no invented SPH', () {
      final r = parseRx(slip('R CYL -0.50 AXIS 180'));
      expect([r.right.sph, r.right.cyl, r.right.axis], [null, -0.5, 180]);
      expect(r.filled, isNot(contains('right.sph')));
    });

    test('tables are untouched (a CYL-only row stays as the columns say)', () {
      final r = parseRx(slip('''
        SPH     CYL     AXIS
R        -     -0.50    180
L      -1.00     -       - '''));
      expect([r.right.sph, r.right.cyl, r.right.axis], [null, -0.5, 180]);
      expect([r.left.sph, r.left.cyl, r.left.axis], [-1.0, null, null]);
    });
  });

  group('AC5: a stray whole number', () {
    test('no cylinder is made up from a positional whole number', () {
      for (final s in ['R -2.00 1', 'R -0.50 90', 'R -0.50 180']) {
        final r = parseRx(slip(s));
        expect(r.right.cyl, isNull, reason: s);
        expect(r.right.axis, isNull, reason: s);
        expect(r.right.sph, isNotNull, reason: s);
        expect(r.right.sph, isNot(0), reason: s);
      }
    });
  });

  group('AC6: too strong for a cylinder', () {
    test('±6.00 is still a cylinder, beyond it is not', () {
      final six = parseRx(slip('R -6.00 x 90  L +6.00 x 90'));
      expect([six.right.sph, six.right.cyl, six.right.axis], [0, -6.0, 90]);
      expect([six.left.sph, six.left.cyl, six.left.axis], [0, 6.0, 90]);

      final beyond = parseRx(slip('R -6.25 x 90  L +8.00 AXIS 45'));
      expect([beyond.right.sph, beyond.right.cyl, beyond.right.axis], [-6.25, null, null]);
      expect([beyond.left.sph, beyond.left.cyl, beyond.left.axis], [8.0, null, null]);
    });
  });

  group('Edge cases', () {
    test('a doubtful lone power is reported as a doubtful CYL, left blank, on a plano SPH', () {
      // Main reads this as "Right SPH -0.30" (blank). With T-001 the axis says it is a
      // cylinder, so the SPH is plano and the unreadable value is the CYL.
      final r = parseRx(slip('R -0.30 x 180'));
      expect(r.right.cyl, isNull);
      expect(r.right.axis, isNull);
      expect(r.doubtful, contains('Right CYL -0.30'));
      expect(r.right.sph, 0);
    });

    test(
      'a near row with a lone power and an axis keeps its near reading (ADD from near minus distance)',
      () {
        // Distance -2.00 / -0.50 x 180; near row where OCR lost the cylinder.
        // On main the near SPH +0.50 gives ADD 2.50; T-001 turns it into a plano
        // near SPH, so the ADD comes out 2.00 (0 - (-2.00)).
        final r = parseRx(slip('''
DV R -2.00 / -0.50 x 180
NV R +0.50 x 180'''));
        expect([r.right.sph, r.right.cyl, r.right.axis], [-2.0, -0.5, 180]);
        expect(r.right.add, anyOf(isNull, 2.5));
      },
      skip: 'T-001 QA bug 1 (P3): the cylinder-alone rule also runs on near rows, '
          'so a near power with an axis becomes plano and the ADD is computed wrong (2.00, main: 2.50)',
    );

    test('a doctor line with an "R" and an "x" in it does not create a cylinder', () {
      final r = parseRx(slip('''
Dr. R. Sharma  Clinic No 4 x 2
R -1.25 DS'''));
      expect(r.right.sph, -1.25);
      expect(r.right.cyl, isNull);
    });
  });
}
