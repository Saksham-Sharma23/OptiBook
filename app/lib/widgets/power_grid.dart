import 'dart:math' as math;

import 'package:flutter/gestures.dart' show EagerGestureRecognizer;
import 'package:flutter/services.dart' show FilteringTextInputFormatter, LengthLimitingTextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../core/clarity.dart';
import '../core/motion.dart';
import '../core/optics.dart';
import '../core/theme.dart';
import '../data/models/prescription.dart';
import 'clarity_page.dart' show showClaritySheet;
import 'common.dart' show ClarityAlert;

class _Head extends StatelessWidget {
  const _Head(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(child: Text(text, style: context.text.labelSmall));
}

class EyeLabel extends StatelessWidget {
  const EyeLabel({super.key, required this.code, required this.name});
  final String code;
  final String name;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(code, style: context.text.titleSmall?.copyWith(letterSpacing: 0.4)),
      Text(name, style: context.text.bodySmall?.copyWith(fontSize: 11.5)),
    ],
  );
}

/// Editable OD/OS power table: SPH, CYL, AXIS, ADD.
class PowerGridEditor extends StatelessWidget {
  const PowerGridEditor({
    super.key,
    required this.right,
    required this.left,
    required this.onRightChanged,
    required this.onLeftChanged,
    this.highlighted = const {},
  });

  final EyePower right;
  final EyePower left;
  final ValueChanged<EyePower> onRightChanged;
  final ValueChanged<EyePower> onLeftChanged;

  /// Cells to point out, e.g. values read from a photo: `right.sph`, `left.axis`.
  final Set<String> highlighted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Row(
          children: [
            SizedBox(width: 52),
            Expanded(child: _Head('SPH')),
            Expanded(child: _Head('CYL')),
            Expanded(child: _Head('AXIS')),
            Expanded(child: _Head('ADD')),
          ],
        ),
        const SizedBox(height: Space.sm),
        _EyeRow(
          code: 'OD',
          name: 'Right',
          power: right,
          other: left,
          onChanged: onRightChanged,
          highlighted: highlighted,
        ),
        const SizedBox(height: Space.sm),
        _EyeRow(
          code: 'OS',
          name: 'Left',
          power: left,
          other: right,
          onChanged: onLeftChanged,
          highlighted: highlighted,
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: right.isEmpty
                ? null
                : () {
                    Motion.tick();
                    onLeftChanged(right.copyWith(va: left.va));
                  },
            icon: const Icon(Icons.south_rounded, size: 18),
            label: const Text('Same as right eye'),
          ),
        ),
      ],
    );
  }
}

class _EyeRow extends StatelessWidget {
  const _EyeRow({
    required this.code,
    required this.name,
    required this.power,
    required this.other,
    required this.onChanged,
    this.highlighted = const {},
  });
  final String code;
  final String name;
  final EyePower power;

  /// The other eye: an empty box starts on its sign and range (most people's
  /// eyes are on the same side).
  final EyePower other;
  final ValueChanged<EyePower> onChanged;
  final Set<String> highlighted;

  @override
  Widget build(BuildContext context) {
    final hasCyl = power.cyl != null && power.cyl != 0;
    bool lit(String field) => highlighted.contains('${name.toLowerCase()}.$field');
    return Row(
      children: [
        SizedBox(
          width: 52,
          child: EyeLabel(code: code, name: name),
        ),
        Expanded(
          child: _Cell(
            text: Optics.power(power.sph),
            label: '$name SPH',
            highlight: lit('sph'),
            onTap: () async {
              final v = await pickPower(
                context,
                title: '$name eye · SPH',
                values: Optics.sphValues,
                current: power.sph,
                suggest: other.sph,
              );
              if (v != null) onChanged(power.copyWith(sph: () => v.value));
            },
          ),
        ),
        Expanded(
          child: _Cell(
            text: Optics.power(power.cyl),
            label: '$name CYL',
            highlight: lit('cyl'),
            onTap: () async {
              final v = await pickPower(
                context,
                title: '$name eye · CYL',
                values: Optics.cylValues,
                current: power.cyl,
                suggest: other.cyl,
              );
              if (v != null) {
                final cleared = v.value == null || v.value == 0;
                onChanged(power.copyWith(cyl: () => v.value, axis: cleared ? () => null : null));
              }
            },
          ),
        ),
        Expanded(
          child: _Cell(
            text: Optics.axis(power.axis),
            label: '$name axis',
            highlight: lit('axis'),
            enabled: hasCyl,
            warning: Optics.missingAxis(power),
            onTap: () async {
              final v = await pickAxis(
                context,
                title: '$name eye · AXIS',
                current: power.axis,
                otherEye: other.isEmpty ? null : (name == 'Right' ? 'Left' : 'Right'),
                suggest: other.axis,
              );
              if (v != null) onChanged(power.copyWith(axis: () => v.value));
            },
          ),
        ),
        Expanded(
          child: _Cell(
            text: Optics.power(power.add),
            label: '$name ADD',
            highlight: lit('add'),
            onTap: () async {
              final v = await pickPower(
                context,
                title: '$name eye · ADD',
                values: Optics.addValues,
                current: power.add,
              );
              if (v != null) onChanged(power.copyWith(add: () => v.value));
            },
          ),
        ),
      ],
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    required this.text,
    required this.onTap,
    required this.label,
    this.enabled = true,
    this.warning = false,
    this.highlight = false,
  });
  final String text;
  final VoidCallback onTap;
  final String label;
  final bool enabled;

  /// To be checked (e.g. read from a photo): tinted in the accent colour.
  final bool highlight;

  /// Needs a value (e.g. AXIS when CYL is set): outlined in the warning colour.
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final t = _Tok.of(context);
    final empty = text.isEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Semantics(
        button: true,
        enabled: enabled,
        label: '$label ${empty ? 'not set' : text}${warning ? ', needed' : ''}${highlight ? ', please check' : ''}',
        child: Material(
          color: warning
              ? t.warningSoft
              : highlight
              ? t.accentSoft
              : (enabled ? t.surfaceMuted : t.surfaceMuted.withValues(alpha: 0.45)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.sm + 2),
            side: warning
                ? BorderSide(color: t.warning, width: 1.5)
                : highlight
                ? BorderSide(color: t.accent.withValues(alpha: 0.55), width: 1.2)
                : BorderSide.none,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(Radii.sm + 2),
            onTap: enabled ? onTap : null,
            child: SizedBox(
              height: 52,
              child: Center(
                child: AnimatedSwitcher(
                  duration: Motion.fast,
                  child: Text(
                    empty ? '—' : text,
                    key: ValueKey(text),
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 16,
                      fontFeatures: tabular,
                      fontWeight: empty ? FontWeight.w400 : FontWeight.w600,
                      color: empty ? t.textTertiary.withValues(alpha: enabled ? 1 : 0.5) : t.text,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Wraps a picked value so "clear" (null) can be told apart from "cancelled".
class Picked<T> {
  const Picked(this.value);
  final T? value;
}

/// Picks a power from [values]. An empty box ([current] null) starts on the sign
/// and range of [suggest], usually the other eye's value.
Future<Picked<double>?> pickPower(
  BuildContext context, {
  required String title,
  required List<double> values,
  double? current,
  double? suggest,
}) {
  return showClaritySheet<Picked<double>>(
    context,
    (_) => _PowerPicker(title: title, values: values, current: current, suggest: suggest),
  );
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.title, required this.onClear});
  final String title;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.sm, Space.sm),
    child: Row(
      children: [
        Expanded(child: Text(title, style: context.text.titleLarge)),
        TextButton(
          onPressed: onClear,
          child: Text('Clear', style: TextStyle(color: _Tok.of(context).textSecondary)),
        ),
      ],
    ),
  );
}

class _PowerPicker extends StatefulWidget {
  const _PowerPicker({required this.title, required this.values, this.current, this.suggest});
  final String title;
  final List<double> values;
  final double? current;
  final double? suggest;

  @override
  State<_PowerPicker> createState() => _PowerPickerState();
}

class _PowerPickerState extends State<_PowerPicker> {
  /// Buttons or number pad. Remembered for the rest of the session, so someone who
  /// prefers typing gets the pad in every box.
  static bool _useKeypad = false;

  /// Whole numbers per tab: 0–6, 7–13, 14–20.
  static const _bandSize = 7;

  /// Starts on the box's own sign, else the other eye's, else minus (the commoner).
  late bool _minus = _startMinus();
  late int _band = _bandOf(widget.current ?? widget.suggest);
  String _typed = '';

  bool _startMinus() {
    for (final v in [widget.current, widget.suggest]) {
      if (v != null && v.abs() > 0.001) return v < 0;
    }
    return true;
  }

  bool get _hasNegative => widget.values.any((v) => v < 0);
  double get _min => widget.values.reduce((a, b) => a < b ? a : b);
  double get _max => widget.values.reduce((a, b) => a > b ? a : b);
  int get _maxWhole => (_max.abs() > _min.abs() ? _max.abs() : _min.abs()).floor();
  int get _bands => _maxWhole ~/ _bandSize + 1;
  int _bandOf(double? v) => v == null ? 0 : (v.abs().floor() ~/ _bandSize).clamp(0, _bands - 1);

  ({double? value, String? problem}) get _parsed =>
      Optics.parseTyped(_typed, negative: _hasNegative && _minus, min: _min, max: _max);

  void _pick(double v) {
    Motion.tick();
    Navigator.pop(context, Picked(v));
  }

  void _key(String k) {
    setState(() {
      switch (k) {
        case '⌫':
          if (_typed.isNotEmpty) _typed = _typed.substring(0, _typed.length - 1);
        case '±':
          _minus = !_minus;
        case '.':
          if (!_typed.contains('.')) _typed = _typed.isEmpty ? '0.' : '$_typed.';
        default:
          if (_typed.replaceAll('.', '').length < 4) _typed += k;
      }
    });
    Motion.tick();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final top = [
      _SheetHeader(title: widget.title, onClear: () => Navigator.pop(context, const Picked<double>(null))),
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
        child: ClaritySegmented<bool>(
          values: const [false, true],
          selected: _useKeypad,
          label: (v) => v ? 'Number pad' : 'Buttons',
          onChanged: (v) => setState(() => _useKeypad = v),
        ),
      ),
    ];
    if (_useKeypad) {
      return SizedBox(
        height: height * 0.7,
        child: Column(children: [...top, Expanded(child: _keypad(context))]),
      );
    }
    // Buttons size to their content; only a very short screen scrolls.
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height * 0.92),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [...top, Flexible(child: SingleChildScrollView(child: _buttons(context)))],
      ),
    );
  }

  /// A big Minus / Plus choice, tabs of whole numbers for strong powers, and the
  /// values in rows of four, one row per whole number (2.00 2.25 2.50 2.75), so
  /// every value is always in the same place and nothing needs scrolling.
  Widget _buttons(BuildContext context) {
    final c = Clarity.of(context);
    Color tone(bool minus) => minus ? c.accent : c.waiting;
    Color onTone(bool minus) => minus ? c.onAccent : c.onInk;

    final lo = _bands > 1 ? _band * _bandSize : 0;
    final hi = _bands > 1 ? lo + _bandSize : _maxWhole + 1;
    final rows = <int, Map<int, double>>{}; // whole number → quarter (0–3) → value
    for (final v in widget.values) {
      if (_hasNegative && (_minus ? v > 0 : v < 0)) continue;
      final m = v.abs();
      final whole = m.floor();
      if (whole < lo || whole >= hi) continue;
      (rows[whole] ??= {})[((m - whole) * 4).round()] = v;
    }
    final wholes = rows.keys.toList()..sort();

    Widget signButton(bool minus) {
      final on = _minus == minus;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          label: minus ? 'Minus' : 'Plus',
          excludeSemantics: true,
          child: Material(
            color: on ? tone(minus) : (minus ? c.accentSoft : c.waitingSoft),
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                Motion.tick();
                setState(() => _minus = minus);
              },
              child: SizedBox(
                height: 54,
                child: Center(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: minus ? '−' : '+',
                          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
                        ),
                        TextSpan(text: minus ? '  Minus' : '  Plus'),
                      ],
                    ),
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: on ? onTone(minus) : tone(minus),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget cell(double? v) {
      if (v == null) return const Expanded(child: SizedBox(height: 48));
      final zero = v.abs() < 0.001;
      final minus = v < 0;
      final selected = widget.current != null && (widget.current! - v).abs() < 0.001;
      final fill = selected ? (zero ? c.ink : tone(minus)) : c.field;
      final digits = selected ? (zero ? c.onInk : onTone(minus)) : c.ink;
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Semantics(
            button: true,
            selected: selected,
            label: Optics.power(v),
            excludeSemantics: true,
            child: Material(
              color: fill,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _pick(v),
                child: SizedBox(
                  height: 48,
                  child: Center(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          if (!zero)
                            TextSpan(
                              text: minus ? '−' : '+',
                              style: TextStyle(
                                color: selected ? digits : tone(minus),
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          TextSpan(text: v.abs().toStringAsFixed(2)),
                        ],
                      ),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        fontFeatures: tabular,
                        color: digits,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page - 4, 0, Space.page - 4, Space.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_hasNegative)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(children: [signButton(true), const SizedBox(width: 10), signButton(false)]),
            ),
          if (_bands > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
              child: ClaritySegmented<int>(
                values: [for (var b = 0; b < _bands; b++) b],
                selected: _band,
                label: (b) => '${b * _bandSize}–${b == _bands - 1 ? _maxWhole : b * _bandSize + _bandSize - 1}',
                onChanged: (b) => setState(() => _band = b),
              ),
            ),
          const SizedBox(height: 10),
          for (final w in wholes)
            Row(children: [for (var q = 0; q < 4; q++) cell(rows[w]![q])]),
        ],
      ),
    );
  }

  Widget _keypad(BuildContext context) {
    final t = _Tok.of(context);
    final parsed = _parsed;
    final sign = _hasNegative ? (_minus ? '−' : '+') : '+';
    final ok = parsed.value != null && parsed.problem == null;
    final shown = _typed.isEmpty ? '' : '$sign$_typed';

    Widget key(String label, {VoidCallback? onTap, Color? color, Color? fg, int flex = 1, String? semantics}) =>
        Expanded(
          flex: flex,
          child: Padding(
            padding: const EdgeInsets.all(Space.xs),
            child: Semantics(
              button: true,
              label: semantics ?? label,
              child: Material(
                color: color ?? t.surfaceMuted,
                borderRadius: BorderRadius.circular(Radii.md),
                child: InkWell(
                  borderRadius: BorderRadius.circular(Radii.md),
                  onTap: onTap ?? () => _key(label),
                  child: Center(
                    child: label == '⌫'
                        ? Icon(Icons.backspace_outlined, color: fg ?? t.text)
                        : Text(
                            label,
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              fontFeatures: tabular,
                              color: fg ?? t.text,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        );

    Widget row(List<Widget> keys) => Expanded(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: keys),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.page - Space.xs, 0, Space.page - Space.xs, Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // What's typed, and how it's read.
          Container(
            height: 76,
            margin: const EdgeInsets.symmetric(horizontal: Space.xs),
            padding: const EdgeInsets.symmetric(horizontal: Space.lg),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(Radii.md),
              border: Border.all(color: parsed.problem != null ? t.warning : t.border, width: 1.5),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    shown.isEmpty ? 'Type the power, e.g. 125 for 1.25' : shown,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: shown.isEmpty
                        ? context.text.bodyMedium
                        : context.text.headlineSmall?.copyWith(fontFeatures: tabular, fontWeight: FontWeight.w600),
                  ),
                ),
                if (parsed.value != null)
                  Text(
                    '= ${Optics.power(parsed.value)}',
                    style: context.text.titleLarge?.copyWith(
                      fontFeatures: tabular,
                      color: ok ? t.accent : t.warning,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 22,
            child: parsed.problem == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(left: Space.sm, top: 4),
                    child: Text(parsed.problem!, style: context.text.bodySmall?.copyWith(color: t.warning)),
                  ),
          ),
          row([key('1'), key('2'), key('3'), key('⌫', semantics: 'Delete')]),
          row([
            key('4'),
            key('5'),
            key('6'),
            _hasNegative
                ? key(_minus ? '− / +' : '+ / −', onTap: () => _key('±'), semantics: 'Switch plus and minus')
                : const Expanded(child: SizedBox()),
          ]),
          row([key('7'), key('8'), key('9'), key('.', semantics: 'Decimal point')]),
          row([
            key('0', flex: 2),
            key(
              'Done',
              flex: 2,
              color: ok ? t.accent : t.surfaceMuted,
              fg: ok ? t.onAccent : t.textTertiary,
              onTap: ok ? () => _pick(parsed.value!) : null,
            ),
          ]),
        ],
      ),
    );
  }
}

/// Picks an AXIS (1–180). Buttons: one tap in 5° steps, with a TABO picture and
/// the other eye's axis ([suggest]) as "Same" and "Mirror". Type: the number typed.
Future<Picked<int>?> pickAxis(
  BuildContext context, {
  required String title,
  int? current,
  String? otherEye,
  int? suggest,
}) {
  return showClaritySheet<Picked<int>>(
    context,
    (_) => _AxisPicker(title: title, current: current, otherEye: otherEye, suggest: suggest),
  );
}

/// The other eye's axis mirrored: astigmatism is often symmetric between the eyes
/// (right 175° with left 5°). 180 and 90 mirror to themselves.
int mirrorAxis(int axis) {
  final m = 180 - axis;
  return m <= 0 ? 180 : m;
}

class _AxisPicker extends StatefulWidget {
  const _AxisPicker({required this.title, this.current, this.otherEye, this.suggest});
  final String title;
  final int? current;
  final String? otherEye;
  final int? suggest;

  @override
  State<_AxisPicker> createState() => _AxisPickerState();
}

class _AxisPickerState extends State<_AxisPicker> {
  /// The axis on the dial: dragged, nudged or typed. Picked with "Use".
  /// 0 is written 180 (an old record may hold 0, which the rules allow).
  late int? _value = widget.current == 0 ? 180 : widget.current;
  late final _typed = TextEditingController(text: _value?.toString() ?? '');
  String? _problem;

  /// 180° is horizontal: drawn to the right end when the finger took it there.
  bool _endRight = false;

  /// Ends in 5 (5…175) rather than 0 (10…180).
  late bool _fives = (widget.current ?? widget.suggest ?? 0) % 10 == 5;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _pick(int v) {
    Motion.tick();
    Navigator.pop(context, Picked(v));
  }

  /// Sets the dial from a drag, a nudge or a quick pick, and shows it in the box.
  void _set(int v, {bool fromTyping = false, bool endRight = false}) {
    if (endRight != _endRight) setState(() => _endRight = endRight);
    if (v == _value) {
      // The same value again after a typing mistake (e.g. 200): show it and allow Use.
      if (!fromTyping && (_problem != null || _typed.text != '$v')) {
        setState(() {
          _problem = null;
          _typed.text = '$v';
          _typed.selection = TextSelection.collapsed(offset: _typed.text.length);
        });
      }
      return;
    }
    if (_passesMark(_value, v)) Motion.tick(); // a click at every 5° passed, like a ruler
    setState(() {
      _value = v;
      _problem = null;
      if (!fromTyping) {
        _typed.text = '$v';
        _typed.selection = TextSelection.collapsed(offset: _typed.text.length);
      }
    });
  }

  /// Whether moving the dial from [from] to [to] reaches or passes a 5° mark: a fast
  /// finger jumps several degrees between touch events and must still click. A jump
  /// across the ends (180 → 1) or a quick pick clicks only if it lands on a mark.
  static bool _passesMark(int? from, int to) {
    if (from == null || (to - from).abs() > 90) return to % 5 == 0;
    final step = to > from ? 1 : -1;
    for (var x = from + step; x != to + step; x += step) {
      if (x % 5 == 0) return true;
    }
    return false;
  }

  /// The axis under a finger at [local] on the dial of [size], 1–180. Past
  /// either end of the half-circle (below the base line) it stays at the end:
  /// 180°, on the side the finger is.
  void _dial(Offset local, Size size) {
    final d = local - _TaboPainter.centreOf(size);
    if (d.dy > 0) {
      _set(180, endRight: d.dx > 0);
      return;
    }
    final deg = (math.atan2(-d.dy, d.dx) * 180 / math.pi).round();
    if (deg <= 0) {
      _set(180, endRight: d.dx > 0); // 0° is written 180; on the base line, the finger's side
    } else {
      _set(deg);
    }
  }

  void _typedChanged(String text) {
    final v = int.tryParse(text);
    if (text.isEmpty) {
      setState(() => _problem = null);
    } else if (v == null || v < 0 || v > 180) {
      setState(() => _problem = 'Between 1 and 180');
    } else {
      _set(v == 0 ? 180 : v, fromTyping: true);
      setState(() => _problem = null);
    }
  }

  void _nudge(int by) {
    final from = _value ?? widget.suggest ?? 90;
    final v = ((from - 1 + by) % 180 + 180) % 180 + 1; // 180 + 1 → 1, 1 − 1 → 180
    _set(v);
  }

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final value = _value;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom + Space.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SheetHeader(title: widget.title, onClear: () => Navigator.pop(context, const Picked<int>(null))),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(Space.page - 4, 0, Space.page - 4, 0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _dialView(c, value),
                  const SizedBox(height: 6),
                  // The number (tap to type) and the only button that closes the sheet.
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        Expanded(child: _readout(c)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ClarityButton(
                            label: value == null ? 'Use' : 'Use $value°',
                            onPressed: value == null || _problem != null ? null : () => _pick(value),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _problem ?? 'Drag the dial, or tap the box to type',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: _problem == null ? c.secondary : c.waiting,
                        fontWeight: _problem == null ? FontWeight.w400 : FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _nudges(c),
                  ..._quickPicks(c),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The TABO half-circle as a dial. It takes every touch, so dragging on it
  /// never scrolls or drags the sheet down.
  Widget _dialView(Clarity c, int? value) {
    return Semantics(
      label: value == null ? 'Axis dial, no axis yet' : 'Axis dial, $value°',
      hint: 'Drag along the half-circle to set the axis',
      child: LayoutBuilder(
        builder: (context, box) {
          final size = Size(box.maxWidth, 150);
          return RawGestureDetector(
            gestures: {
              EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                EagerGestureRecognizer.new,
                (_) {},
              ),
            },
            child: Listener(
              onPointerDown: (e) => _dial(e.localPosition, size),
              onPointerMove: (e) => _dial(e.localPosition, size),
              child: CustomPaint(
                size: size,
                painter: _TaboPainter(
                  axis: value,
                  endRight: _endRight,
                  line: c.accent,
                  scale: c.hairline,
                  text: c.secondary,
                  ink: c.ink,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// The axis as a number. Tap it to type; the keyboard's Done only hides the
  /// keyboard ("Use" picks).
  Widget _readout(Clarity c) {
    final number = TextStyle(fontSize: 26, fontWeight: FontWeight.w700, fontFeatures: tabular, color: c.ink);
    return TextField(
      controller: _typed,
      // Right-aligned, so the number and its ° read together: "175°".
      textAlign: TextAlign.end,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.done,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
      style: number,
      decoration: InputDecoration(
        hintText: 'Type',
        hintStyle: TextStyle(fontSize: 18, color: c.secondary),
        suffixText: '°',
        suffixStyle: number,
        isDense: true,
        filled: true,
        fillColor: c.surface,
        contentPadding: const EdgeInsets.fromLTRB(0, 12, 14, 12),
        // Looks like a box to type in: an outline and a keyboard.
        prefixIcon: Icon(Icons.keyboard_alt_outlined, size: 22, color: c.accentText),
        prefixIconConstraints: const BoxConstraints(minWidth: 46),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.accent.withValues(alpha: 0.55), width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.accent, width: 2),
        ),
      ),
      onChanged: _typedChanged,
    );
  }

  /// −5 −1 +1 +5, to land on an exact degree after the dial.
  Widget _nudges(Clarity c) {
    Widget nudge(int by) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Semantics(
          button: true,
          label: by < 0 ? 'Axis minus ${-by}' : 'Axis plus $by',
          excludeSemantics: true,
          child: Material(
            color: c.field,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _nudge(by),
              child: SizedBox(
                height: 46,
                child: Center(
                  child: Text(
                    by < 0 ? '−${-by}' : '+$by',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, fontFeatures: tabular, color: c.ink),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Row(children: [nudge(-5), nudge(-1), nudge(1), nudge(5)]);
  }

  /// Quick picks: the other eye's axis, and every 5°. They set the dial; only
  /// "Use" closes, so a slip of the finger is easy to fix.
  List<Widget> _quickPicks(Clarity c) {
    final values = [for (var a = _fives ? 5 : 10; a <= 180; a += 10) a];
    final other = widget.suggest;

    void choose(int a) {
      FocusScope.of(context).unfocus();
      _set(a);
    }

    Widget button(int a) {
      final selected = _value == a;
      final fg = selected ? c.onAccent : c.ink;
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Semantics(
            button: true,
            selected: selected,
            label: '$a°',
            excludeSemantics: true,
            child: Material(
              color: selected ? c.accent : c.field,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => choose(a),
                child: SizedBox(
                  height: 46,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CustomPaint(
                        size: const Size(14, 14),
                        painter: _AxisGlyph(a, selected ? c.onAccent : c.secondary),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$a',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, fontFeatures: tabular, color: fg),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget chip(String label, int a) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: Material(
            color: c.accentSoft,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => choose(a),
              child: SizedBox(
                height: 44,
                child: Center(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      fontFeatures: tabular,
                      color: c.accentText,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return [
      if (other != null && widget.otherEye != null) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
          child: Text(
            '${widget.otherEye} eye is $other°',
            style: TextStyle(fontSize: 13.5, color: c.secondary, fontWeight: FontWeight.w500),
          ),
        ),
        Row(
          children: [
            chip('Same $other°', other),
            if (mirrorAxis(other) != other) chip('Mirror ${mirrorAxis(other)}°', mirrorAxis(other)),
          ],
        ),
      ],
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
        child: ClaritySegmented<bool>(
          values: const [false, true],
          selected: _fives,
          label: (v) => v ? 'Ends in ·5' : 'Ends in ·0',
          onChanged: (v) => setState(() => _fives = v),
        ),
      ),
      for (var r = 0; r < 3; r++) Row(children: [for (var i = 0; i < 6; i++) button(values[r * 6 + i])]),
    ];
  }
}

/// A small line at [axis] degrees (0 on the right, counter-clockwise), as on a
/// TABO scale: 180 lies flat, 90 stands up, 45 leans right.
class _AxisGlyph extends CustomPainter {
  _AxisGlyph(this.axis, this.color);
  final int axis;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2 - 1;
    final centre = size.center(Offset.zero);
    final a = axis * 3.141592653589793 / 180;
    final d = Offset(r * _cos(a), -r * _sin(a));
    canvas.drawLine(
      centre - d,
      centre + d,
      Paint()
        ..color = color
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_AxisGlyph old) => old.axis != axis || old.color != color;
}

/// The TABO half-circle (0° right, 90° top, 180° left) with the chosen axis drawn
/// from the centre, and its value under it.
class _TaboPainter extends CustomPainter {
  _TaboPainter({
    required this.axis,
    this.endRight = false,
    required this.line,
    required this.scale,
    required this.text,
    required this.ink,
  });
  final int? axis;

  /// Draw 180° to the right end (where 0 is) rather than the left.
  final bool endRight;
  final Color line;
  final Color scale;
  final Color text;
  final Color ink;

  static const _pi = 3.141592653589793;

  void _label(Canvas canvas, String s, Offset at, Color color, double size, {FontWeight weight = FontWeight.w500}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(fontSize: size, color: color, fontWeight: weight, fontFeatures: tabular),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
  }

  /// The centre of the half-circle in a dial of [size]; the axis is measured from it.
  static Offset centreOf(Size size) => Offset(size.width / 2, size.height - 22);

  static double radiusOf(Size size) => (size.height - 48).clamp(30.0, size.width / 2 - 30);

  @override
  void paint(Canvas canvas, Size size) {
    // Room above the arc for the 90 label and below the centre for the base line.
    final r = radiusOf(size);
    final centre = centreOf(size);
    final arc = Paint()
      ..color = scale
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawArc(Rect.fromCircle(center: centre, radius: r), _pi, _pi, false, arc);
    canvas.drawLine(centre - Offset(r, 0), centre + Offset(r, 0), arc);
    for (var d = 0; d <= 180; d += 5) {
      final a = d * _pi / 180;
      final dir = Offset(_cos(a), -_sin(a));
      final major = d % 45 == 0;
      final len = major ? 11.0 : (d % 15 == 0 ? 7.0 : 4.0);
      canvas.drawLine(centre + dir * (r - len), centre + dir * r, arc..strokeWidth = major ? 2 : 1.3);
      if (major) _label(canvas, '$d', centre + dir * (r + 13), text, 11.5);
    }
    if (axis case final ax?) {
      final a = (ax == 180 && endRight ? 0 : ax) * _pi / 180;
      final end = centre + Offset(_cos(a), -_sin(a)) * (r - 2);
      canvas.drawLine(
        centre,
        end,
        Paint()
          ..color = line
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(centre, 4.5, Paint()..color = line);
      canvas.drawCircle(end, 9, Paint()..color = line);
      canvas.drawCircle(end, 4, Paint()..color = const Color(0xFFFFFFFF));
    } else {
      canvas.drawCircle(centre, 3.5, Paint()..color = scale);
      _label(canvas, 'Drag here', centre - Offset(0, r / 2), text, 13);
    }
  }

  @override
  bool shouldRepaint(_TaboPainter old) =>
      old.axis != axis || old.endRight != endRight || old.line != line || old.ink != ink;
}

double _sin(double a) => math.sin(a);
double _cos(double a) => math.cos(a);

/// Read-only power table for detail screens and lists.
class PowerTable extends StatelessWidget {
  const PowerTable({super.key, required this.right, required this.left, this.compact = false});
  final EyePower right;
  final EyePower left;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = _Tok.of(context);
    final showAdd = right.add != null || left.add != null;
    final showVa = !compact && (right.va.isNotEmpty || left.va.isNotEmpty);

    Widget cell(String v) => Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 6 : 9),
      child: Center(
        child: Text(
          v.isEmpty ? '—' : v,
          style: TextStyle(
            fontFeatures: tabular,
            fontSize: compact ? 14 : 15,
            fontWeight: v.isEmpty ? FontWeight.w400 : FontWeight.w600,
            color: v.isEmpty ? t.textTertiary : t.text,
          ),
        ),
      ),
    );

    TableRow row(String code, String name, EyePower p) => TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: compact
              ? Text(code, style: context.text.titleSmall?.copyWith(color: t.textSecondary))
              : EyeLabel(code: code, name: name),
        ),
        cell(Optics.power(p.sph)),
        cell(Optics.power(p.cyl)),
        cell(Optics.axis(p.axis)),
        if (showAdd) cell(Optics.power(p.add)),
        if (showVa) cell(p.va),
      ],
    );

    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      columnWidths: {0: FixedColumnWidth(compact ? 36 : 52)},
      border: TableBorder(horizontalInside: BorderSide(color: t.border)),
      children: [
        TableRow(
          children: [
            const SizedBox(),
            for (final h in ['SPH', 'CYL', 'AXIS', if (showAdd) 'ADD', if (showVa) 'VA'])
              Padding(padding: const EdgeInsets.only(bottom: 6), child: _Head(h)),
          ],
        ),
        row('OD', 'Right', right),
        row('OS', 'Left', left),
      ],
    );
  }
}

/// Shows unusual values in an entered power (see [Optics.rxWarnings]); true if
/// the person chooses to save anyway.
Future<bool> confirmRxWarnings(BuildContext context, List<String> warnings) async {
  final save = await showDialog<bool>(
    context: context,
    builder: (ctx) => ClarityAlert(
      title: 'Check these values',
      message: warnings.map((w) => '•  $w').join('\n'),
      action: 'Save anyway',
      cancel: 'Go back and fix',
    ),
  );
  return save ?? false;
}

/// The colour names these widgets were written with, mapped to the redesign's.
class _Tok {
  const _Tok(this.c);
  final Clarity c;
  static _Tok of(BuildContext context) => _Tok(Clarity.of(context));

  Color get surface => c.surface;
  Color get surfaceMuted => c.field;
  Color get border => c.hairline;
  Color get accent => c.accent;
  Color get accentSoft => c.accentSoft;
  Color get onAccent => c.onAccent;
  Color get warning => c.waiting;
  Color get warningSoft => c.waitingSoft;
  Color get text => c.ink;
  Color get textSecondary => c.secondary;
  Color get textTertiary => c.secondary.withValues(alpha: 0.75);
}
