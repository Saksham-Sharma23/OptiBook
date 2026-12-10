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
              final v = await pickAxis(context, title: '$name eye · AXIS', current: power.axis);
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

Future<Picked<int>?> pickAxis(BuildContext context, {required String title, int? current}) {
  final controller = TextEditingController(text: current?.toString() ?? '');
  return showClaritySheet<Picked<int>>(context, (ctx) {
    final t = _Tok.of(ctx);
    void submit() {
      final v = int.tryParse(controller.text);
      if (v != null && v >= 0 && v <= 180) {
        Motion.tick();
        Navigator.pop(ctx, Picked(v == 0 ? 180 : v));
      }
    }

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom + Space.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SheetHeader(title: title, onClear: () => Navigator.pop(ctx, const Picked<int>(null))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: controller,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  style: context.text.headlineSmall?.copyWith(fontFeatures: tabular),
                  decoration: const InputDecoration(
                    labelText: 'Axis',
                    helperText: 'Between 1 and 180',
                    suffixText: '°',
                  ),
                  onSubmitted: (_) => submit(),
                ),
                const SizedBox(height: Space.lg),
                Text('COMMON', style: ctx.text.labelSmall),
                const SizedBox(height: Space.sm),
                Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    for (final a in const [10, 20, 45, 90, 135, 160, 170, 180])
                      Material(
                        color: t.surfaceMuted,
                        borderRadius: BorderRadius.circular(Radii.sm),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(Radii.sm),
                          onTap: () {
                            Motion.tick();
                            Navigator.pop(ctx, Picked(a));
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            child: Text(
                              '$a°',
                              style: TextStyle(fontFeatures: tabular, fontWeight: FontWeight.w600, color: t.text),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: Space.xl),
                FilledButton(onPressed: submit, child: const Text('Done')),
              ],
            ),
          ),
        ],
      ),
    );
  });
}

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
