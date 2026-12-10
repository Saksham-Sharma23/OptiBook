import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/data/models/prescription.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/data/repositories/repositories.dart';
import 'package:optibook/data/scan/rx_parser.dart';
import 'package:optibook/data/scan/text_scanner.dart';
import 'package:optibook/widgets/scan_rx.dart';

import 'support/test_app.dart';

/// Returns the words of a fixed slip instead of running ML Kit.
class FakeScanner implements TextScanner {
  FakeScanner(this.words);
  final List<OcrWord> words;
  int reads = 0;

  @override
  bool get available => true;

  @override
  Future<List<OcrWord>> read(String imagePath) async {
    reads++;
    return words;
  }
}

/// Keeps "stored" photos in memory (no file system or image compression in tests).
class FakePhotoStore implements PhotoStore {
  @override
  Future<String> store(String pickedPath) async => '/stored/slip.jpg';

  @override
  Future<void> remove(String storedPath) async {}
}

/// Lays [text] out the way ML Kit reports a printed slip: one word per
/// whitespace-separated run, boxed by its line and character column.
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
  group('Inline prescriptions', () {
    test('R / L rows with cylinder, axis, a shared ADD and PD', () {
      final r = parseRx(slip('''
Dr. Mehta Eye Clinic
Name: Ramesh Kumar   Age 52
R:  -1.25 / -0.50 x 90
L:  -1.50 / -0.75 x 180
ADD +2.00
PD 62'''));
      expect(r.right.sph, -1.25);
      expect(r.right.cyl, -0.5);
      expect(r.right.axis, 90);
      expect(r.right.add, 2.0);
      expect(r.left.sph, -1.5);
      expect(r.left.cyl, -0.75);
      expect(r.left.axis, 180);
      expect(r.left.add, 2.0);
      expect(r.ipdDistance, 62);
      expect(r.powerCount, 8);
      expect(r.doubtful, isEmpty);
    });

    test('named values and plano', () {
      final r = parseRx(slip('''
Right eye:  SPH -3.00  CYL -1.25  AXIS 45   V/A 6/9
Left eye:   SPH PL'''));
      expect(r.right.sph, -3.0);
      expect(r.right.cyl, -1.25);
      expect(r.right.axis, 45);
      expect(r.right.va, '6/9');
      expect(r.left.sph, 0);
      expect(r.left.cyl, isNull);
    });

    test('both eyes on one line', () {
      final r = parseRx(slip('OD -2.00 -1.00 X 175 ADD +1.50    OS -1.75 DS ADD +1.50'));
      expect(r.right.sph, -2.0);
      expect(r.right.cyl, -1.0);
      expect(r.right.axis, 175);
      expect(r.right.add, 1.5);
      expect(r.left.sph, -1.75);
      expect(r.left.add, 1.5);
    });

    test('common OCR slips are corrected', () {
      final r = parseRx(slip('''
OD  -1.O0 DS
OS  - 0,75 / -0.25 × 18O'''));
      expect(r.right.sph, -1.0);
      expect(r.left.sph, -0.75);
      expect(r.left.cyl, -0.25);
      expect(r.left.axis, 180);
    });

    test('a minus sign written with a dash character', () {
      final r = parseRx(slip('R  −2.50  –0.75 x 10'));
      expect(r.right.sph, -2.5);
      expect(r.right.cyl, -0.75);
      expect(r.right.axis, 10);
    });

    test('monocular PD is added up and is never read as an axis', () {
      final r = parseRx(slip('''
PD:  R 31  L 31.5
R  -1.00 -0.50 x 90'''));
      expect(r.ipdDistance, 62.5);
      expect(r.right.axis, 90);
      expect(r.left.isEmpty, isTrue);
    });
  });

  // T-001: one power with a written axis is a cylinder on a plano sphere.
  group('Cylinder written alone', () {
    test('"-0.50 DC x 180" on each eye fills CYL and AXIS with a plano SPH', () {
      final r = parseRx(slip('R -0.50 DC x 180   L -0.75 DC x 170'));
      expect([r.right.sph, r.right.cyl, r.right.axis], [0, -0.5, 180]);
      expect([r.left.sph, r.left.cyl, r.left.axis], [0, -0.75, 170]);
      expect(r.filled, containsAll(['right.sph', 'right.cyl', 'right.axis', 'left.sph', 'left.cyl', 'left.axis']));
      expect(r.doubtful, isEmpty);
    });

    test('a plus cylinder with an axis and an ADD, as on handwritten sheets', () {
      final r = parseRx(slip('R +1.50 x 45 ADD +2.50'));
      expect([r.right.sph, r.right.cyl, r.right.axis, r.right.add], [0, 1.5, 45, 2.5]);
    });

    test('an AXIS label works like "x"', () {
      final r = parseRx(slip('R -0.50 AXIS 90'));
      expect([r.right.sph, r.right.cyl, r.right.axis], [0, -0.5, 90]);
    });

    test('powers that already say what they are stay as they are', () {
      final both = parseRx(slip('R -1.00 / -0.50 x 90'));
      expect([both.right.sph, both.right.cyl, both.right.axis], [-1.0, -0.5, 90]);

      final sphere = parseRx(slip('R -1.50 DS'));
      expect([sphere.right.sph, sphere.right.cyl, sphere.right.axis], [-1.5, null, null]);

      final plano = parseRx(slip('R PL / -0.50 x 180'));
      expect([plano.right.sph, plano.right.cyl, plano.right.axis], [0, -0.5, 180]);

      final named = parseRx(slip('Right eye:  SPH -0.50  AXIS 180'));
      expect([named.right.sph, named.right.cyl], [-0.5, null]);
    });

    test('a stray whole number never turns a sphere into a cylinder', () {
      final r = parseRx(slip('R -2.00 1'));
      expect([r.right.sph, r.right.cyl], [-2.0, null]);
    });

    test('a power too strong for a cylinder is not moved to CYL', () {
      final r = parseRx(slip('R -8.00 x 90'));
      expect([r.right.sph, r.right.cyl, r.right.axis], [-8.0, null, null]);
    });
  });

  group('Tables', () {
    test('SPH CYL AXIS ADD headers with RE / LE rows', () {
      final r = parseRx(slip('''
        SPH     CYL     AXIS    ADD
RE     -2.00   -0.75    175    +1.50
LE     -2.25   -0.50     10    +1.50'''));
      expect([r.right.sph, r.right.cyl, r.right.axis, r.right.add], [-2.0, -0.75, 175, 1.5]);
      expect([r.left.sph, r.left.cyl, r.left.axis, r.left.add], [-2.25, -0.5, 10, 1.5]);
    });

    test('a blank cell (dash) stays blank', () {
      final r = parseRx(slip('''
        SPH     CYL     AXIS
R      +1.00     -       -
L      +1.25   -0.25    90'''));
      expect(r.right.sph, 1.0);
      expect(r.right.cyl, isNull);
      expect(r.left.cyl, -0.25);
      expect(r.left.axis, 90);
    });

    test('right and left eye side by side, with distance and near rows', () {
      final r = parseRx(slip('''
            RIGHT EYE                     LEFT EYE
        SPH    CYL    AXIS  VA      SPH    CYL    AXIS  VA
D.V.   +0.50  -0.25   90   6/6     +0.75    -      -   6/9
N.V.   +2.50                       +2.75'''));
      expect(r.right.sph, 0.5);
      expect(r.right.cyl, -0.25);
      expect(r.right.axis, 90);
      expect(r.right.va, '6/6');
      expect(r.right.add, 2.0, reason: 'near +2.50 minus distance +0.50');
      expect(r.left.sph, 0.75);
      expect(r.left.cyl, isNull);
      expect(r.left.va, '6/9');
      expect(r.left.add, 2.0);
    });

    test('a slightly uneven scan still lines up', () {
      // Words of one row a few pixels apart vertically, columns a little off.
      final words = [
        const OcrWord('SPH', left: 100, right: 140, top: 0, bottom: 24),
        const OcrWord('CYL', left: 200, right: 240, top: 3, bottom: 27),
        const OcrWord('AXIS', left: 300, right: 350, top: 5, bottom: 29),
        const OcrWord('R', left: 10, right: 20, top: 44, bottom: 68),
        const OcrWord('-0.75', left: 95, right: 150, top: 46, bottom: 70),
        const OcrWord('-1.00', left: 208, right: 262, top: 49, bottom: 73),
        const OcrWord('120', left: 306, right: 338, top: 51, bottom: 75),
      ];
      final r = parseRx(words);
      expect([r.right.sph, r.right.cyl, r.right.axis], [-0.75, -1.0, 120]);
    });
  });

  group('Doubtful values are left blank', () {
    test('powers that are not quarter steps, and an impossible axis', () {
      final r = parseRx(slip('R  -1.30  -0.50 x 200'));
      expect(r.right.sph, isNull);
      expect(r.right.cyl, -0.5);
      expect(r.right.axis, isNull);
      expect(r.doubtful, containsAll(['Right SPH -1.30', 'Right AXIS 200']));
    });

    // "L -2.00 x 90" is a plano cylinder (T-001, "Cylinder written alone"); a power
    // named SPH stays a sphere, and its axis means nothing.
    test('an axis without a cylinder is dropped', () {
      final r = parseRx(slip('L  SPH -2.00  AXIS 90'));
      expect(r.left.sph, -2.0);
      expect(r.left.axis, isNull);
      expect(r.filled, isNot(contains('left.axis')));
    });

    test('handwriting-like text and other notes give nothing', () {
      final r = parseRx(slip('''
Rx   take rest
follow up after 2 weeks
Tab. Paracetamol 500 mg'''));
      expect(r.isEmpty, isTrue);
    });

    test("a doctor's initial is not an eye label", () {
      final r = parseRx(slip('''
Dr. R. K. Gupta   Reg No 12345   Ph 98765 43210
R  -0.50 DS'''));
      expect(r.right.sph, -0.5);
      expect(r.doubtful, isEmpty);
    });

    test('nothing at all', () {
      expect(parseRx(const []).isEmpty, isTrue);
    });
  });

  group('Merging into the form', () {
    final scan = parseRx(slip('''
R  -1.25  -0.50 x 90
L  -1.00'''));

    test('a scanned cylinder brings its axis; untouched boxes keep their value', () {
      const before = EyePower(sph: 2, cyl: -1, axis: 45, add: 1.5);
      final right = mergeScan(before, scan, 'right');
      expect([right.sph, right.cyl, right.axis, right.add], [-1.25, -0.5, 90, 1.5]);
      final left = mergeScan(before, scan, 'left');
      expect([left.sph, left.cyl, left.axis], [-1.0, -1.0, 45], reason: 'no cylinder read for the left eye');
    });

    test('editing a highlighted box marks it as checked', () {
      final keys = {...scan.filled};
      final after = uncheckEdited(keys, 'right', scan.right, scan.right.copyWith(sph: () => -1.5));
      expect(after, isNot(contains('right.sph')));
      expect(after, containsAll(['right.cyl', 'right.axis', 'left.sph']));
    });
  });

  testWidgets('Scan prescription fills the Rx form and attaches the photo', (tester) async {
    final scanner = FakeScanner(slip('''
        SPH     CYL     AXIS    ADD
RE     -2.00   -0.75    175    +1.50
LE     -2.25   -0.50     10    +1.50
PD 63'''));
    final router = await pumpOptiBook(tester, overrides: [
      textScannerProvider.overrideWithValue(scanner),
      slipPhotoPickerProvider.overrideWithValue((_) async => '/camera/slip.jpg'),
      photoStoreProvider.overrideWithValue(FakePhotoStore()),
    ]);
    router.go('/prescriptions/new?customerId=c1');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await tester.ensureVisible(find.text('Scan prescription'));
    await tester.tap(find.text('Scan prescription'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('Take a photo'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(scanner.reads, 1);
    expect(find.textContaining('Filled 8 values and IPD from the photo'), findsOneWidget);
    for (final v in ['-2.00', '-0.75', '175°', '-2.25', '-0.50', '10°']) {
      expect(find.text(v), findsOneWidget, reason: v);
    }
    expect(find.text('+1.50'), findsNWidgets(2));
    expect(find.widgetWithText(TextField, '63'), findsOneWidget);
  });
}
