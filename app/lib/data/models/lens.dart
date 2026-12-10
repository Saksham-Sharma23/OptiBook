import 'prescription.dart';

// What a spectacle lens is: its design, material, coatings, photochromic, tint,
// brand, and whether it's a pair or one side. Tried out in the power calculator
// first; New order will use the same spec.

enum LensDesign {
  singleVision('Single vision'),
  kryptok('KT', 'Kryptok'),
  dBifocal('D-bifocal'),
  progressive('Progressive'),
  office('Office');

  const LensDesign(this.label, [this.hint]);
  final String label;

  /// Shop shorthand explained, e.g. KT is Kryptok.
  final String? hint;

  /// Lenses that need an ADD (reading power).
  bool get forNear => this != singleVision;
}

enum LensMaterial {
  cr39('CR-39', '1.50'),
  poly('Poly', '1.59'),
  index156('1.56'),
  index160('1.60'),
  index167('1.67'),
  index174('1.74'),
  glass('Glass');

  const LensMaterial(this.label, [this.hint]);
  final String label;
  final String? hint;
}

enum LensCoating {
  hardCoat('HC', 'hard coat'),
  antiReflection('ARC / HMC'),
  blueCut('Blue-cut');

  const LensCoating(this.label, [this.hint]);
  final String label;
  final String? hint;

  /// How it's written in a lens's name.
  String get short => this == antiReflection ? 'ARC' : label;
}

enum Photochromic {
  none('None'),
  photogrey('PG', 'Photogrey'),
  transitions('Transitions', 'plastic');

  const Photochromic(this.label, [this.hint]);
  final String label;
  final String? hint;
}

enum LensTint {
  none('None'),
  solid('Solid'),
  gradient('Gradient'),
  polarised('Polarised');

  const LensTint(this.label);
  final String label;
}

enum LensSide {
  pair('Pair'),
  right('Right only'),
  left('Left only');

  const LensSide(this.label);
  final String label;
}

/// The brands offered as one tap; any other can be typed.
const kLensBrands = ['Kodak', 'Essilor', 'Zeiss', 'Hoya', 'House'];

class LensSpec {
  const LensSpec({
    this.design,
    this.material,
    this.coatings = const {},
    this.photochromic = Photochromic.none,
    this.tint = LensTint.none,
    this.brand = '',
    this.side = LensSide.pair,
  });

  final LensDesign? design;
  final LensMaterial? material;
  final Set<LensCoating> coatings;
  final Photochromic photochromic;
  final LensTint tint;
  final String brand;
  final LensSide side;

  /// Enough to name and price: a design and a material.
  bool get complete => design != null && material != null;

  /// "Progressive · 1.56 · ARC + Blue-cut", as on a bill or a lab slip.
  String get title => [
    if (design != null) design!.label,
    if (material != null) material!.label,
    if (coatings.isNotEmpty)
      [
        for (final c in LensCoating.values)
          if (coatings.contains(c)) c.short,
      ].join(' + '),
    if (photochromic != Photochromic.none) photochromic.label,
    if (tint != LensTint.none) '${tint.label} tint',
  ].join(' · ');

  /// What the price list knows it by: the lens and its brand (one price per pair).
  String get priceName => [title, if (brand.trim().isNotEmpty) brand.trim()].join(' · ');

  /// The rest, in a line: "Kodak · pair".
  String get details => [if (brand.trim().isNotEmpty) brand.trim(), side.label.toLowerCase()].join(' · ');

  /// The share of a pair's price this lens costs: one side is half.
  double get priceShare => side == LensSide.pair ? 1 : 0.5;

  LensSpec copyWith({
    LensDesign? design,
    LensMaterial? material,
    Set<LensCoating>? coatings,
    Photochromic? photochromic,
    LensTint? tint,
    String? brand,
    LensSide? side,
  }) => LensSpec(
    design: design ?? this.design,
    material: material ?? this.material,
    coatings: coatings ?? this.coatings,
    photochromic: photochromic ?? this.photochromic,
    tint: tint ?? this.tint,
    brand: brand ?? this.brand,
    side: side ?? this.side,
  );
}

/// Advice from the power: which designs and materials suit it.
abstract final class LensAdvice {
  /// The largest ADD of the two eyes, or null when neither has one.
  static double? add(EyePower right, EyePower left) {
    final adds = [right.add, left.add].whereType<double>().where((a) => a > 0);
    return adds.isEmpty ? null : adds.reduce((a, b) => a > b ? a : b);
  }

  /// The strongest power in any meridian (SPH, or SPH + CYL), ignoring sign.
  static double strongest(EyePower right, EyePower left) {
    var m = 0.0;
    for (final p in [right, left]) {
      final sph = p.sph ?? 0;
      for (final v in [sph, sph + (p.cyl ?? 0)]) {
        if (v.abs() > m) m = v.abs();
      }
    }
    return m;
  }

  static String _plus(double v) => '+${v.toStringAsFixed(2)}';

  static String? design(EyePower right, EyePower left) {
    final a = add(right, left);
    if (a != null) return 'ADD ${_plus(a)} in this power: KT, D-bifocal or Progressive.';
    if (strongest(right, left) > 0) return 'No ADD in this power: single vision.';
    return null;
  }

  static String? material(EyePower right, EyePower left) {
    final m = strongest(right, left);
    if (m == 0) return null;
    final p = '±${m.toStringAsFixed(2)}';
    if (m <= 2) return 'Strongest power $p: CR-39 is fine. Poly for children and rimless frames.';
    if (m <= 4) return 'Up to ±4.00, 1.56 is thin enough. Above ±6.00, use 1.67 or 1.74.';
    if (m <= 6) return 'Strongest power $p: 1.60 keeps it thin.';
    if (m <= 8) return 'Strongest power $p: choose 1.67 for a thin lens.';
    return 'Strongest power $p: choose 1.74, the thinnest.';
  }
}
