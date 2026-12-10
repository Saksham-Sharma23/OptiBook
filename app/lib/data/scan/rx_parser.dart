import '../models/prescription.dart';

// Reads eye power from the words ML Kit found on a photo of a prescription slip.
//
// Handles the layouts printed slips use:
//   * inline rows        R: -1.25 / -0.50 x 90  ADD +2.00
//   * a table            SPH CYL AXIS ADD headers, with R and L rows
//   * side-by-side       RIGHT EYE | LEFT EYE groups of columns, with Distance / Near rows
// and fixes common OCR slips (O for 0, decimal commas, ×, units like D/DS, a sign
// split from its number). A value that isn't a real lens power (e.g. -1.30) is left
// blank and reported, never guessed: the person always checks the result.

/// One word ML Kit recognised, with its box on the image.
class OcrWord {
  const OcrWord(this.text, {required this.left, required this.top, required this.right, required this.bottom});
  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  double get cy => (top + bottom) / 2;
  double get height => bottom - top;
}

/// What a scan found. [filled] names the values it set, e.g. `right.sph`, `ipdDistance`.
class RxScan {
  const RxScan({
    this.right = const EyePower(),
    this.left = const EyePower(),
    this.ipdDistance,
    this.ipdNear,
    this.filled = const {},
    this.doubtful = const [],
  });
  final EyePower right;
  final EyePower left;
  final double? ipdDistance;
  final double? ipdNear;
  final Set<String> filled;

  /// Values that looked like powers but can't be right, e.g. "Right SPH -1.30".
  final List<String> doubtful;

  bool get isEmpty => filled.isEmpty;

  /// Lens values only (not vision or IPD).
  int get powerCount => filled.where((k) => !k.endsWith('.va') && !k.startsWith('ipd')).length;
}

/// Parses [words] (any order) into an [RxScan].
RxScan parseRx(List<OcrWord> words) => _Parser(words).run();

// ---------------------------------------------------------------------------

enum _K { eyeR, eyeL, both, sph, cyl, axis, add, va, pd, dist, near, number, vision, x, sign, other }

const _headerKinds = {_K.sph, _K.cyl, _K.axis, _K.add, _K.va, _K.pd};

class _Tok {
  _Tok(this.kind, this.text, this.left, this.right, this.height, {this.value, this.decimal = false});
  final _K kind;
  final String text;
  final double left;
  final double right;
  final double height;
  final double? value;
  final bool decimal;
  double get cx => (left + right) / 2;
}

const _labels = {
  'R': _K.eyeR,
  'RE': _K.eyeR,
  'RT': _K.eyeR,
  'RIGHT': _K.eyeR,
  'OD': _K.eyeR,
  'L': _K.eyeL,
  'LE': _K.eyeL,
  'LT': _K.eyeL,
  'LEFT': _K.eyeL,
  'OS': _K.eyeL,
  'BE': _K.both,
  'OU': _K.both,
  'BOTH': _K.both,
  'SPH': _K.sph,
  'SPHERE': _K.sph,
  'SPHERICAL': _K.sph,
  'SP': _K.sph,
  'CYL': _K.cyl,
  'CYLINDER': _K.cyl,
  'CYLINDRICAL': _K.cyl,
  'CY': _K.cyl,
  'AXIS': _K.axis,
  'AX': _K.axis,
  'AXS': _K.axis,
  'ADD': _K.add,
  'ADDITION': _K.add,
  'VA': _K.va,
  'V': _K.va,
  'VISION': _K.va,
  'ACUITY': _K.va,
  'PD': _K.pd,
  'IPD': _K.pd,
  'DV': _K.dist,
  'DIST': _K.dist,
  'DISTANCE': _K.dist,
  'FAR': _K.dist,
  'NV': _K.near,
  'NEAR': _K.near,
  'READING': _K.near,
  'X': _K.x,
};

const _plano = {'PL', 'PLANO', 'PLAN'};

final _dashes = RegExp('[−‐‑‒–—―~]');
final _times = RegExp('[×✕✖*]');
final _letterO = RegExp(r'(?<=[\d.+-])[Oo]|[Oo](?=[\d.,]\d)');
final _comma = RegExp(r'(\d),(\d)');
final _units = RegExp(r'(\d)(?:DS|DC|D)(?![A-Za-z])', caseSensitive: false);
final _tokenRe = RegExp(r'(?:6|20)/\d{1,3}|[+-]?\d*\.\d+|[+-]?\d+|[A-Za-z]+(?:\.[A-Za-z]+)*\.?|[+-]');

String _normalize(String s) => s
    .replaceAll(_dashes, '-')
    .replaceAll(_times, 'x')
    .replaceAll(RegExp('[°º]'), '')
    .replaceAll(_letterO, '0')
    .replaceAllMapped(_comma, (m) => '${m[1]}.${m[2]}')
    .replaceAllMapped(_units, (m) => m[1]!);

List<_Tok> _tokens(OcrWord w) {
  final text = _normalize(w.text);
  final n = text.isEmpty ? 1 : text.length;
  final width = w.right - w.left;
  final out = <_Tok>[];
  for (final m in _tokenRe.allMatches(text)) {
    final s = m[0]!;
    final left = w.left + width * m.start / n;
    final right = w.left + width * m.end / n;
    _Tok tok(_K k, {double? value, bool decimal = false}) =>
        _Tok(k, s, left, right, w.height, value: value, decimal: decimal);
    if (RegExp(r'^(?:6|20)/\d').hasMatch(s)) {
      out.add(tok(_K.vision));
    } else if (RegExp(r'^[+-]?\d*\.?\d+$').hasMatch(s)) {
      out.add(tok(_K.number, value: double.parse(s.startsWith('+') ? s.substring(1) : s), decimal: s.contains('.')));
    } else if (s == '+' || s == '-') {
      out.add(tok(_K.sign));
    } else {
      final word = s.toUpperCase().replaceAll('.', '');
      if (_plano.contains(word)) {
        out.add(tok(_K.number, value: 0, decimal: true));
      } else {
        out.add(tok(_labels[word] ?? _K.other));
      }
    }
  }
  return out;
}

/// Joins a lone "+"/"-" to the number right after it ("- 1.25" → -1.25).
List<_Tok> _mergeSigns(List<_Tok> row) {
  final out = <_Tok>[];
  for (var i = 0; i < row.length; i++) {
    final t = row[i];
    final next = i + 1 < row.length ? row[i + 1] : null;
    if (t.kind == _K.sign &&
        next != null &&
        next.kind == _K.number &&
        !next.text.startsWith(RegExp('[+-]')) &&
        next.left - t.right < 1.5 * t.height) {
      final v = next.value!;
      out.add(
        _Tok(
          _K.number,
          '${t.text}${next.text}',
          t.left,
          next.right,
          next.height,
          value: t.text == '-' ? -v : v,
          decimal: next.decimal,
        ),
      );
      i++;
    } else {
      out.add(t);
    }
  }
  return out;
}

class _Eye {
  double? sph, cyl, add, nearSph;
  int? axis;
  String? va;
}

/// A column of a power table: what it holds, and for which eye or distance.
class _Col {
  _Col(this.kind, this.cx);
  final _K kind;
  final double cx;
  _K? eye; // eyeR / eyeL, when columns are grouped by eye
  _K? type; // dist / near, when columns are grouped by distance
}

class _Parser {
  _Parser(List<OcrWord> words) : rows = _group(words);

  final List<List<_Tok>> rows;
  final eyes = {_K.eyeR: _Eye(), _K.eyeL: _Eye()};
  final filled = <String>{};
  final doubtful = <String>[];
  double? ipdDistance;
  double? ipdNear;
  double? globalAdd;

  static List<List<_Tok>> _group(List<OcrWord> words) {
    final sorted = words.where((w) => w.text.trim().isNotEmpty).toList()..sort((a, b) => a.cy.compareTo(b.cy));
    final rows = <List<OcrWord>>[];
    final centres = <double>[];
    final heights = <double>[];
    for (final w in sorted) {
      final i = rows.length - 1;
      if (i >= 0 && (w.cy - centres[i]).abs() < 0.5 * (w.height > heights[i] ? w.height : heights[i])) {
        rows[i].add(w);
        centres[i] = rows[i].map((x) => x.cy).reduce((a, b) => a + b) / rows[i].length;
      } else {
        rows.add([w]);
        centres.add(w.cy);
        heights.add(w.height);
      }
    }
    return [
      for (final r in rows) _mergeSigns([for (final w in r..sort((a, b) => a.left.compareTo(b.left))) ..._tokens(w)]),
    ];
  }

  static String _eyeName(_K e) => e == _K.eyeR ? 'Right' : 'Left';
  static String _key(_K e) => e == _K.eyeR ? 'right' : 'left';

  RxScan run() {
    final used = <int>{};
    _tables(used);
    for (var i = 0; i < rows.length; i++) {
      if (!used.contains(i)) _inline(rows[i]);
    }
    for (final row in rows) {
      _pd(row);
    }
    return _result();
  }

  // ----------------------------------------------------------------- tables

  bool _isHeader(List<_Tok> row) {
    // "R SPH -1.25 CYL -0.50" names its columns but is a row of values, not a header.
    if (row.any((t) => t.kind == _K.number)) return false;
    final kinds = row.map((t) => t.kind).where(_headerKinds.contains).toSet();
    return kinds.contains(_K.sph) && kinds.length >= 2 || kinds.containsAll({_K.cyl, _K.axis});
  }

  void _tables(Set<int> used) {
    for (var h = 0; h < rows.length; h++) {
      if (!_isHeader(rows[h])) continue;
      used.add(h);
      final cols = [
        for (final t in rows[h])
          if (_headerKinds.contains(t.kind)) _Col(t.kind, t.cx),
      ]..sort((a, b) => a.cx.compareTo(b.cx));
      _labelGroups(cols, h);
      final gaps = [for (var i = 1; i < cols.length; i++) cols[i].cx - cols[i - 1].cx]..sort();
      final tol = 0.6 * (gaps.isEmpty ? rows[h].first.height * 4 : gaps[gaps.length ~/ 2]);
      final groupedByEye = cols.any((c) => c.eye != null);

      var valueRows = 0;
      for (var r = h + 1; r < rows.length && !_isHeader(rows[r]); r++) {
        final row = rows[r];
        final values = row.where((t) => t.kind == _K.number || t.kind == _K.vision).toList();
        if (values.isEmpty) continue;
        final firstCol = cols.first.cx - tol;
        final label = row.where((t) => t.cx < firstCol || t.kind != _K.number);
        final rowEye = label.map((t) => t.kind).where((k) => k == _K.eyeR || k == _K.eyeL || k == _K.both).firstOrNull;
        var rowType = label.map((t) => t.kind).where((k) => k == _K.dist || k == _K.near).firstOrNull;
        if (rowType == null && row.any((t) => t.kind == _K.add && t.cx < firstCol)) rowType = _K.add;
        if (rowEye == null && rowType == null && valueRows >= 2) break; // past the table
        used.add(r);
        for (final v in values) {
          final col = cols.reduce((a, b) => (a.cx - v.cx).abs() <= (b.cx - v.cx).abs() ? a : b);
          if ((col.cx - v.cx).abs() > tol) continue;
          final eye =
              col.eye ?? rowEye ?? (groupedByEye || valueRows > 1 ? null : (valueRows == 0 ? _K.eyeR : _K.eyeL));
          final type = col.type ?? rowType ?? (groupedByEye ? (valueRows == 0 ? _K.dist : _K.near) : _K.dist);
          if (eye == null) continue;
          for (final e in eye == _K.both ? [_K.eyeR, _K.eyeL] : [eye]) {
            _apply(e, type, col.kind, v);
          }
        }
        valueRows++;
      }
    }
  }

  /// Side-by-side tables repeat SPH: each group of columns belongs to the eye (or
  /// distance) written above it.
  void _labelGroups(List<_Col> cols, int header) {
    if (cols.where((c) => c.kind == _K.sph).length < 2) return;
    final groups = <List<_Col>>[];
    for (final c in cols) {
      if (groups.isEmpty || c.kind == _K.sph && groups.last.any((x) => x.kind == _K.sph)) groups.add([]);
      groups.last.add(c);
    }
    final above = [
      for (var r = header - 2; r <= header; r++)
        if (r >= 0) ...rows[r],
    ];
    final eyeLabels = above.where((t) => t.kind == _K.eyeR || t.kind == _K.eyeL).toList();
    final typeLabels = above.where((t) => t.kind == _K.dist || t.kind == _K.near).toList();
    _K? nearest(List<_Tok> labels, double x) =>
        labels.isEmpty ? null : labels.reduce((a, b) => (a.cx - x).abs() <= (b.cx - x).abs() ? a : b).kind;
    for (var i = 0; i < groups.length; i++) {
      final g = groups[i];
      final x = g.map((c) => c.cx).reduce((a, b) => a + b) / g.length;
      final type = eyeLabels.isEmpty ? nearest(typeLabels, x) : null;
      final eye = type != null ? null : (nearest(eyeLabels, x) ?? (i == 0 ? _K.eyeR : (i == 1 ? _K.eyeL : null)));
      for (final c in g) {
        c.eye = eye;
        c.type = type;
      }
    }
  }

  // ----------------------------------------------------------------- inline rows

  void _inline(List<_Tok> row) {
    if (row.any((t) => t.kind == _K.pd)) return; // "PD R 31 L 31" holds no powers
    final type = row.map((t) => t.kind).where((k) => k == _K.dist || k == _K.near).firstOrNull ?? _K.dist;
    // An "ADD +2.00" line with no eye applies to both eyes.
    if (!row.any((t) => t.kind == _K.eyeR || t.kind == _K.eyeL || t.kind == _K.both)) {
      final i = row.indexWhere((t) => t.kind == _K.add);
      if (i >= 0) {
        final v = row.skip(i + 1).where((t) => t.kind == _K.number).firstOrNull;
        final add = v == null ? null : _power(v, 0.75, 3.5, 'ADD');
        if (add != null) globalAdd ??= add;
      }
      return;
    }
    // Split at each eye label: "R -1.25  L -1.50" holds two eyes.
    _K? eye;
    var seg = <_Tok>[];
    void flush() {
      if (eye != null) {
        for (final e in eye == _K.both ? [_K.eyeR, _K.eyeL] : [eye]) {
          _segment(e, type, seg);
        }
      }
      seg = [];
    }

    for (final t in row) {
      if (t.kind == _K.eyeR || t.kind == _K.eyeL || t.kind == _K.both) {
        flush();
        eye = t.kind;
      } else if (eye != null) {
        seg.add(t);
      }
    }
    flush();
  }

  /// Values after an eye label, in the usual order SPH, CYL, AXIS (after "x"), ADD.
  void _segment(_K eye, _K type, List<_Tok> toks) {
    // "Dr. R. K. Gupta, Reg No 12345": an R with no power after it is not an eye.
    if (!toks.any((t) => t.kind == _K.vision || t.kind == _K.number && (t.decimal || t.value == 0))) return;
    _K? expect;
    final order = [_K.sph, _K.cyl, _K.add];
    var next = 0;
    // What each number is, and whether a label or "x" said so (rather than its place).
    final picks = <({_K kind, _Tok tok, bool labelled})>[];
    for (final t in toks) {
      if (t.kind == _K.pd) break; // the rest is the PD
      if (const {_K.sph, _K.cyl, _K.axis, _K.add, _K.va}.contains(t.kind)) {
        expect = t.kind;
      } else if (t.kind == _K.x) {
        expect = _K.axis;
      } else if (t.kind == _K.vision) {
        _apply(eye, type, _K.va, t);
        expect = null;
      } else if (t.kind == _K.number) {
        final kind =
            expect ??
            (!t.decimal && t.value != 0
                ? _K
                      .axis // a whole number after the powers is the axis
                : (next < order.length ? order[next] : null));
        final labelled = expect != null;
        expect = null;
        if (kind == null) continue;
        picks.add((kind: kind, tok: t, labelled: labelled));
        final i = order.indexOf(kind);
        if (i >= next) next = i + 1;
      }
    }
    // Distance rows only: on a near row the lone power is the near SPH (the ADD comes from it).
    if (type == _K.dist) _cylinderAlone(picks);
    for (final p in picks) {
      _apply(eye, type, p.kind, p.tok);
    }
  }

  /// "R -0.50 DC x 180" or "+1.50 x 45": one power and a written axis is a
  /// cylinder on a plano sphere, not a sphere (an axis needs a cylinder). Only
  /// when the axis follows "x" or AXIS, so a stray number can't invent a cylinder,
  /// and only for a value that is a real cylinder power (a decimal in 0.25 steps,
  /// up to 6.00): an unreadable one such as -0.30 is left as today, never turned
  /// into a plano SPH that looks valid.
  static void _cylinderAlone(List<({_K kind, _Tok tok, bool labelled})> picks) {
    final powers = picks.where((p) => p.kind == _K.sph || p.kind == _K.cyl).toList();
    if (powers.length != 1) return;
    final only = powers.single;
    if (only.kind != _K.sph || only.labelled) return;
    if (!picks.any((p) => p.kind == _K.axis && p.labelled)) return;
    final v = only.tok.value!;
    final quarter = ((v * 4) - (v * 4).round()).abs() < 0.01;
    if (!only.tok.decimal || !quarter || v == 0 || v.abs() > 6) return;
    final t = only.tok;
    final plano = _Tok(_K.number, 'PL', t.left, t.left, t.height, value: 0, decimal: true);
    picks[picks.indexOf(only)] = (kind: _K.cyl, tok: t, labelled: false);
    picks.insert(0, (kind: _K.sph, tok: plano, labelled: false));
  }

  // ----------------------------------------------------------------- PD

  void _pd(List<_Tok> row) {
    final i = row.indexWhere((t) => t.kind == _K.pd);
    if (i < 0) return;
    final nums = row.skip(i + 1).where((t) => t.kind == _K.number).map((t) => t.value!).toList();
    // Monocular PD written per eye (R 31 / L 31.5): add them up.
    if (nums.length == 2 && nums.every((v) => v >= 25 && v <= 40)) {
      _setIpd(nums[0] + nums[1], near: false);
      return;
    }
    final mm = nums.where((v) => v >= 40 && v <= 80).toList();
    if (mm.isNotEmpty) _setIpd(mm[0], near: row.any((t) => t.kind == _K.near));
    if (mm.length > 1) _setIpd(mm[1], near: true);
  }

  void _setIpd(double v, {required bool near}) {
    if (near) {
      if (ipdNear != null) return;
      ipdNear = v;
      filled.add('ipdNear');
    } else {
      if (ipdDistance != null) return;
      ipdDistance = v;
      filled.add('ipdDistance');
    }
  }

  // ----------------------------------------------------------------- values

  /// A lens power: within [min, max] and a multiple of 0.25. "2" (no decimal point) is
  /// too ambiguous to trust, except 0 for plano.
  double? _power(_Tok t, double min, double max, String what, [_K? eye]) {
    final v = t.value!;
    final quarter = ((v * 4) - (v * 4).round()).abs() < 0.01;
    if ((t.decimal || v == 0) && v >= min && v <= max && quarter) return v == 0 ? 0 : v;
    doubtful.add('${eye == null ? '' : '${_eyeName(eye)} '}$what ${t.text}');
    return null;
  }

  void _apply(_K eye, _K type, _K kind, _Tok t) {
    final e = eyes[eye]!;
    final k = _key(eye);
    void set(String field, bool isSet, void Function() assign) {
      if (isSet) return; // the first reading wins
      assign();
      filled.add('$k.$field');
    }

    if (kind == _K.va) {
      if (t.kind == _K.vision && type != _K.near) set('va', e.va != null, () => e.va = t.text.toUpperCase());
      return;
    }
    if (t.kind != _K.number) return;
    if (kind == _K.pd) {
      final v = t.value!;
      if (v >= 40 && v <= 80) _setIpd(v, near: type == _K.near);
      return;
    }
    if (type == _K.add || kind == _K.add) {
      final v = _power(t, 0.75, 3.5, 'ADD', eye);
      if (v != null) set('add', e.add != null, () => e.add = v);
      return;
    }
    if (type == _K.near) {
      if (kind == _K.sph) {
        final v = _power(t, -20, 20, 'near SPH', eye);
        if (v != null) e.nearSph ??= v;
      }
      return;
    }
    switch (kind) {
      case _K.sph:
        final v = _power(t, -20, 20, 'SPH', eye);
        if (v != null) set('sph', e.sph != null, () => e.sph = v);
      case _K.cyl:
        final v = _power(t, -6, 6, 'CYL', eye);
        if (v != null && v != 0) set('cyl', e.cyl != null, () => e.cyl = v);
      case _K.axis:
        final v = t.value!;
        if (v == v.roundToDouble() && v >= 0 && v <= 180) {
          set('axis', e.axis != null, () => e.axis = v == 0 ? 180 : v.toInt());
        } else {
          doubtful.add('${_eyeName(eye)} AXIS ${t.text}');
        }
      default:
        break;
    }
  }

  RxScan _result() {
    EyePower power(_K eye) {
      final e = eyes[eye]!;
      final k = _key(eye);
      // A near SPH gives the ADD: near power minus distance power.
      if (e.add == null && e.nearSph != null) {
        final add = e.nearSph! - (e.sph ?? 0);
        if (add >= 0.75 && add <= 3.5) {
          e.add = double.parse(add.toStringAsFixed(2));
          filled.add('$k.add');
        }
      }
      if (e.add == null && globalAdd != null) {
        e.add = globalAdd;
        filled.add('$k.add');
      }
      // An axis without a cylinder means nothing.
      if (e.cyl == null && e.axis != null) {
        e.axis = null;
        filled.remove('$k.axis');
      }
      return EyePower(sph: e.sph, cyl: e.cyl, axis: e.axis, add: e.add, va: e.va ?? '');
    }

    final right = power(_K.eyeR);
    final left = power(_K.eyeL);
    return RxScan(
      right: right,
      left: left,
      ipdDistance: ipdDistance,
      ipdNear: ipdNear,
      filled: filled,
      doubtful: doubtful.toSet().toList(),
    );
  }
}
