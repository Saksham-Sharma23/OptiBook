import '../data/models/prescription.dart';

/// Lens power helpers: value lists for pickers, formatting and calculations.
class Optics {
  Optics._();

  static List<double> _range(double from, double to, double step) {
    final n = ((to - from) / step).round();
    return [for (var i = 0; i <= n; i++) double.parse((from + i * step).toStringAsFixed(2))];
  }

  /// -20.00 … +20.00 in 0.25 steps.
  static final sphValues = _range(-20, 20, 0.25);

  /// -6.00 … +6.00 in 0.25 steps.
  static final cylValues = _range(-6, 6, 0.25);

  /// +0.75 … +3.50 in 0.25 steps.
  static final addValues = _range(0.75, 3.5, 0.25);

  /// "+1.25", "-0.50", "0.00"; empty for null.
  static String power(double? v) {
    if (v == null) return '';
    if (v.abs() < 0.001) return '0.00';
    return '${v > 0 ? '+' : '-'}${v.abs().toStringAsFixed(2)}';
  }

  static String axis(int? v) => v == null ? '' : '$v°';

  /// One-line summary, e.g. "-1.25 / -0.50 × 90  ADD +2.00".
  static String summary(EyePower p) {
    if (p.isEmpty) return '—';
    final parts = <String>[power(p.sph ?? 0)];
    if (p.cyl != null && p.cyl != 0) parts.add('/ ${power(p.cyl)} × ${p.axis ?? '-'}');
    if (p.add != null) parts.add('  ADD ${power(p.add)}');
    return parts.join(' ');
  }

  static int? normaliseAxis(int? axis) {
    if (axis == null) return null;
    var a = axis % 180;
    if (a <= 0) a += 180;
    return a;
  }

  /// Converts plus-cyl ⇄ minus-cyl form. SPH' = SPH + CYL, CYL' = −CYL, AXIS' = AXIS ± 90.
  static EyePower transpose(EyePower p) {
    if (p.cyl == null || p.cyl == 0) return p;
    final sph = (p.sph ?? 0) + p.cyl!;
    return EyePower(
      sph: _round(sph),
      cyl: _round(-p.cyl!),
      axis: p.axis == null ? null : normaliseAxis(p.axis! + 90),
      add: p.add,
      va: p.va,
    );
  }

  /// A cross power (mixed astigmatism): the lens's two principal powers, SPH and
  /// SPH + CYL, lie on opposite sides of zero, so it can't be written with SPH and
  /// CYL of the same sign. Not the same as "the signs differ": +2.00 / −1.00 is not
  /// a cross (it is +1.00 / +1.00), +1.00 / −2.50 is.
  static bool isCross(EyePower p) {
    final sph = p.sph, cyl = p.cyl;
    if (sph == null || cyl == null || cyl == 0) return false;
    return sph * (sph + cyl) < -1e-9;
  }

  /// The power as a supplier stocks it (BR-RX-07). Stock lenses are labelled with
  /// SPH and CYL of the same sign (the −/− and +/+ charts), so a power written with
  /// opposite signs is transposed to that form; a [isCross] power has no such form and
  /// goes in minus-cylinder form. [transposed] means the axis to fit at moved 90°.
  /// The prescription itself is never changed: this is worked out when shown.
  static ({EyePower power, bool transposed, bool cross}) supplierForm(EyePower p) {
    final sph = p.sph ?? 0, cyl = p.cyl;
    if (cyl == null || cyl == 0 || sph == 0) return (power: p, transposed: false, cross: false);
    if (isCross(p)) {
      return cyl > 0 ? (power: transpose(p), transposed: true, cross: true) : (power: p, transposed: false, cross: true);
    }
    if ((sph > 0) == (cyl > 0)) return (power: p, transposed: false, cross: false);
    return (power: transpose(p), transposed: true, cross: false);
  }

  /// Reading (near) power: distance SPH + ADD, cylinder unchanged.
  static EyePower nearPower(EyePower p) {
    if (p.add == null) return p;
    return EyePower(sph: _round((p.sph ?? 0) + p.add!), cyl: p.cyl, axis: p.axis, va: p.va);
  }

  /// Spherical equivalent: SPH + CYL / 2, rounded to the nearest 0.25.
  static double? sphericalEquivalent(EyePower p) {
    if (p.sph == null && p.cyl == null) return null;
    final se = (p.sph ?? 0) + (p.cyl ?? 0) / 2;
    return (se * 4).round() / 4;
  }

  static double _round(double v) => double.parse(v.toStringAsFixed(2));

  /// Reads a power typed on the number pad. Opticians often skip the decimal point:
  /// "125" means 1.25 and "1000" means 10.00, so a whole number above [max] is read
  /// as hundredths ("50" → 0.50 for CYL); one within range stays whole ("5" → 5.00).
  /// Returns the value (null when nothing is typed) or what's wrong with it.
  static ({double? value, String? problem}) parseTyped(
    String typed, {
    required bool negative,
    required double min,
    required double max,
  }) {
    final t = typed.trim();
    if (t.isEmpty || t == '.') return (value: null, problem: null);
    double? v;
    if (t.contains('.')) {
      v = double.tryParse(t);
    } else {
      final n = int.tryParse(t);
      if (n != null) v = n <= max.abs() ? n.toDouble() : n / 100;
    }
    if (v == null) return (value: null, problem: 'Type a number like 1.25');
    if (negative && v != 0) v = -v;
    v = _round(v);
    if (((v * 4) - (v * 4).round()).abs() > 1e-9) {
      return (value: v, problem: 'Powers go in steps of 0.25 (e.g. 1.25, 1.50)');
    }
    if (v < min - 1e-9 || v > max + 1e-9) {
      return (value: v, problem: 'Must be between ${power(min)} and ${power(max)}');
    }
    return (value: v, problem: null);
  }

  /// Usual adult IPD (distance), in mm. Outside this a value is probably a typo.
  static const ipdUsualMin = 50.0;
  static const ipdUsualMax = 75.0;

  /// True when an eye has cylinder power but no axis: the lens can't be made.
  static bool missingAxis(EyePower p) => p.cyl != null && p.cyl != 0 && p.axis == null;

  /// A warning about an IPD value, or null if it looks normal. [near] compares with [distance].
  static String? ipdWarning(double? value, {bool near = false, double? distance}) {
    if (value == null) return null;
    final min = near ? ipdUsualMin - 4 : ipdUsualMin;
    if (value < min || value > ipdUsualMax) return 'Unusual. Most adults are ${min.toInt()}–${ipdUsualMax.toInt()} mm';
    if (near && distance != null && value >= distance) return 'Near is usually 2–4 mm less than distance';
    return null;
  }

  /// Things on a prescription worth a second look before saving. Empty when it looks fine.
  /// These are warnings, not errors: the person can still save.
  static List<String> rxWarnings({required EyePower right, required EyePower left, double? ipdDistance, double? ipdNear}) {
    String n(String eye, EyePower p) => '$eye eye: CYL ${power(p.cyl)} has no AXIS.';
    final warnings = <String>[
      if (missingAxis(right)) n('Right', right),
      if (missingAxis(left)) n('Left', left),
      if ((right.add == null) != (left.add == null) && (!right.isEmpty && !left.isEmpty))
        'ADD is entered for the ${right.add != null ? 'right' : 'left'} eye only.',
    ];
    final d = ipdWarning(ipdDistance);
    if (d != null) warnings.add('IPD distance ${_mm(ipdDistance!)} mm: ${d.toLowerCase()}.');
    final nw = ipdWarning(ipdNear, near: true, distance: ipdDistance);
    if (nw != null) warnings.add('IPD near ${_mm(ipdNear!)} mm: ${nw.toLowerCase()}.');
    return warnings;
  }

  static String _mm(double v) => v % 1 == 0 ? v.toInt().toString() : v.toString();
}
