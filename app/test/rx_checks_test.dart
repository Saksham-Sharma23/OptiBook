import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/core/optics.dart';
import 'package:optibook/data/models/prescription.dart';

void main() {
  const plain = EyePower(sph: -1.25);

  test('a normal prescription has no warnings', () {
    expect(Optics.rxWarnings(right: const EyePower(sph: -1, cyl: -0.5, axis: 90), left: plain, ipdDistance: 63, ipdNear: 60),
        isEmpty);
  });

  test('CYL without AXIS is flagged for that eye', () {
    final w = Optics.rxWarnings(right: const EyePower(sph: -1, cyl: -0.75), left: const EyePower(cyl: -0.5, axis: 180));
    expect(w, ['Right eye: CYL -0.75 has no AXIS.']);
    expect(Optics.missingAxis(const EyePower(cyl: 0)), isFalse, reason: 'zero cylinder needs no axis');
  });

  test('ADD on one eye only is flagged', () {
    final w = Optics.rxWarnings(right: const EyePower(sph: 1, add: 2), left: const EyePower(sph: 1));
    expect(w.single, contains('right eye only'));
  });

  test('unusual IPD values are flagged', () {
    expect(Optics.rxWarnings(right: plain, left: plain, ipdDistance: 36).single, contains('IPD distance 36 mm'));
    expect(Optics.rxWarnings(right: plain, left: plain, ipdDistance: 640).single, contains('unusual'));
    expect(Optics.rxWarnings(right: plain, left: plain, ipdDistance: 62, ipdNear: 64).single, contains('less than distance'));
    expect(Optics.ipdWarning(null), isNull);
    expect(Optics.ipdWarning(58, near: true, distance: 62), isNull);
  });

  group('number pad', () {
    ({double? value, String? problem}) sph(String t, {bool minus = true}) =>
        Optics.parseTyped(t, negative: minus, min: -20, max: 20);

    test('reads the shorthand opticians use', () {
      expect(sph('125').value, -1.25);
      expect(sph('275', minus: false).value, 2.75);
      expect(sph('1000').value, -10.0);
      expect(sph('5').value, -5.0);
      expect(sph('2.5').value, -2.5);
      expect(sph('0').value, 0.0);
      expect(Optics.parseTyped('50', negative: true, min: -6, max: 6).value, -0.5, reason: 'CYL: 50 is 0.50');
      expect(Optics.parseTyped('2', negative: false, min: 0.75, max: 3.5).value, 2.0, reason: 'ADD');
    });

    test('flags values that aren’t in 0.25 steps or are out of range', () {
      expect(sph('130').problem, contains('0.25'));
      expect(sph('2125').problem, contains('between'));
      expect(Optics.parseTyped('0.5', negative: false, min: 0.75, max: 3.5).problem, contains('between'));
      expect(sph('').value, isNull);
      expect(sph('').problem, isNull);
    });
  });
}
