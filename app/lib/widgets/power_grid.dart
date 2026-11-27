import 'package:material_ui/material_ui.dart';

import '../core/motion.dart';
import '../core/optics.dart';
import '../core/theme.dart';
import '../data/models/prescription.dart';
import 'common.dart';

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
  });

  final EyePower right;
  final EyePower left;
  final ValueChanged<EyePower> onRightChanged;
  final ValueChanged<EyePower> onLeftChanged;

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
        _EyeRow(code: 'OD', name: 'Right', power: right, onChanged: onRightChanged),
        const SizedBox(height: Space.sm),
        _EyeRow(code: 'OS', name: 'Left', power: left, onChanged: onLeftChanged),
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
  const _EyeRow({required this.code, required this.name, required this.power, required this.onChanged});
  final String code;
  final String name;
  final EyePower power;
  final ValueChanged<EyePower> onChanged;

  @override
  Widget build(BuildContext context) {
    final hasCyl = power.cyl != null && power.cyl != 0;
    return Row(
      children: [
        SizedBox(width: 52, child: EyeLabel(code: code, name: name)),
        Expanded(
          child: _Cell(
            text: Optics.power(power.sph),
            label: '$name SPH',
            onTap: () async {
              final v = await pickPower(context, title: '$name eye · SPH', values: Optics.sphValues, current: power.sph);
              if (v != null) onChanged(power.copyWith(sph: () => v.value));
            },
          ),
        ),
        Expanded(
          child: _Cell(
            text: Optics.power(power.cyl),
            label: '$name CYL',
            onTap: () async {
              final v = await pickPower(context, title: '$name eye · CYL', values: Optics.cylValues, current: power.cyl);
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
            enabled: hasCyl,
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
            onTap: () async {
              final v = await pickPower(context, title: '$name eye · ADD', values: Optics.addValues, current: power.add);
              if (v != null) onChanged(power.copyWith(add: () => v.value));
            },
          ),
        ),
      ],
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.text, required this.onTap, required this.label, this.enabled = true});
  final String text;
  final VoidCallback onTap;
  final String label;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final empty = text.isEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Semantics(
        button: true,
        enabled: enabled,
        label: '$label ${empty ? 'not set' : text}',
        child: Material(
          color: enabled ? t.surfaceMuted : t.surfaceMuted.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(Radii.sm + 2),
          child: InkWell(
            borderRadius: BorderRadius.circular(Radii.sm + 2),
            onTap: enabled ? onTap : null,
            child: SizedBox(
              height: 50,
              child: Center(
                child: AnimatedSwitcher(
                  duration: Motion.fast,
                  child: Text(
                    empty ? '—' : text,
                    key: ValueKey(text),
                    style: TextStyle(
                      fontSize: 15,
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

Future<Picked<double>?> pickPower(BuildContext context, {required String title, required List<double> values, double? current}) {
  return showModalBottomSheet<Picked<double>>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _PowerPicker(title: title, values: values, current: current),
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
            TextButton(onPressed: onClear, child: Text('Clear', style: TextStyle(color: context.tokens.textSecondary))),
          ],
        ),
      );
}

class _PowerPicker extends StatefulWidget {
  const _PowerPicker({required this.title, required this.values, this.current});
  final String title;
  final List<double> values;
  final double? current;

  @override
  State<_PowerPicker> createState() => _PowerPickerState();
}

class _PowerPickerState extends State<_PowerPicker> {
  late bool _minus = widget.current == null ? true : widget.current! <= 0;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final hasNegative = widget.values.any((v) => v < 0);
    final shown = hasNegative ? widget.values.where((v) => _minus ? v <= 0 : v >= 0).toList() : [...widget.values];
    if (hasNegative && _minus) shown.sort((a, b) => b.compareTo(a));

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.62,
      child: Column(
        children: [
          _SheetHeader(title: widget.title, onClear: () => Navigator.pop(context, const Picked<double>(null))),
          if (hasNegative)
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
              child: Segmented<bool>(
                values: const [true, false],
                selected: _minus,
                label: (v) => v ? 'Minus  −' : 'Plus  +',
                onChanged: (v) => setState(() => _minus = v),
              ),
            ),
          Expanded(
            child: AnimatedSwitcher(
              duration: Motion.medium,
              child: GridView.builder(
                key: ValueKey(_minus),
                padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: Space.sm,
                  crossAxisSpacing: Space.sm,
                  childAspectRatio: 1.75,
                ),
                itemCount: shown.length,
                itemBuilder: (_, i) {
                  final v = shown[i];
                  final selected = widget.current != null && (widget.current! - v).abs() < 0.001;
                  return Material(
                    color: selected ? t.accent : t.surfaceMuted,
                    borderRadius: BorderRadius.circular(Radii.sm + 2),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(Radii.sm + 2),
                      onTap: () {
                        Motion.tick();
                        Navigator.pop(context, Picked(v));
                      },
                      child: Center(
                        child: Text(
                          Optics.power(v),
                          style: TextStyle(
                            fontFeatures: tabular,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: selected ? t.onAccent : t.text,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<Picked<int>?> pickAxis(BuildContext context, {required String title, int? current}) {
  final controller = TextEditingController(text: current?.toString() ?? '');
  return showModalBottomSheet<Picked<int>>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final t = ctx.tokens;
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
                    decoration: const InputDecoration(labelText: 'Axis', helperText: 'Between 1 and 180', suffixText: '°'),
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
                              child: Text('$a°', style: TextStyle(fontFeatures: tabular, fontWeight: FontWeight.w600, color: t.text)),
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
    },
  );
}

/// Read-only power table for detail screens and lists.
class PowerTable extends StatelessWidget {
  const PowerTable({super.key, required this.right, required this.left, this.compact = false});
  final EyePower right;
  final EyePower left;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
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

    TableRow row(String code, String name, EyePower p) => TableRow(children: [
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
        ]);

    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      columnWidths: {0: FixedColumnWidth(compact ? 36 : 52)},
      border: TableBorder(horizontalInside: BorderSide(color: t.border)),
      children: [
        TableRow(children: [
          const SizedBox(),
          for (final h in ['SPH', 'CYL', 'AXIS', if (showAdd) 'ADD', if (showVa) 'VA'])
            Padding(padding: const EdgeInsets.only(bottom: 6), child: _Head(h)),
        ]),
        row('OD', 'Right', right),
        row('OS', 'Left', left),
      ],
    );
  }
}
