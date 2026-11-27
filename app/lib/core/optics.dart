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
}
