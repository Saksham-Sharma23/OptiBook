import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/motion.dart';
import '../../data/models/lens.dart';
import '../../data/models/prescription.dart';

/// Every choice about a lens as rows of chips, one card: design, material,
/// coatings, photochromic, tint, brand and pair / one side. Tips under design
/// and material come from the power entered above it.
class LensPicker extends StatelessWidget {
  const LensPicker({super.key, required this.lens, required this.right, required this.left, required this.onChanged});
  final LensSpec lens;
  final EyePower right;
  final EyePower left;
  final ValueChanged<LensSpec> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final designTip = LensAdvice.design(right, left);
    final materialTip = LensAdvice.material(right, left);
    final brands = [...kLensBrands, if (lens.brand.isNotEmpty && !kLensBrands.contains(lens.brand)) lens.brand];

    void set(LensSpec next) {
      Motion.tick();
      onChanged(next);
    }

    Widget section(String title, Widget body, {String? note, String? tip}) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: title),
                  if (note != null)
                    TextSpan(
                      text: '  $note',
                      style: inter(12.5, c.secondary, weight: FontWeight.w500),
                    ),
                ],
              ),
              style: inter(13, c.secondary, weight: FontWeight.w600),
            ),
          ),
          body,
          if (tip != null) _Tip(tip),
        ],
      ),
    );

    return ClarityGroup(
      children: [
        section(
          'Design',
          _Chips<LensDesign>(
            values: LensDesign.values,
            label: (d) => d.label,
            hint: (d) => d.hint,
            selected: (d) => lens.design == d,
            onTap: (d) => set(lens.copyWith(design: d)),
          ),
          tip: designTip,
        ),
        section(
          'Material',
          _Chips<LensMaterial>(
            values: LensMaterial.values,
            label: (m) => m.label,
            hint: (m) => m.hint,
            selected: (m) => lens.material == m,
            onTap: (m) => set(lens.copyWith(material: m)),
          ),
          tip: materialTip,
        ),
        section(
          'Coatings',
          _Chips<LensCoating>(
            values: LensCoating.values,
            label: (k) => k.label,
            hint: (k) => k.hint,
            selected: (k) => lens.coatings.contains(k),
            check: true,
            onTap: (k) => set(
              lens.copyWith(
                coatings: lens.coatings.contains(k) ? ({...lens.coatings}..remove(k)) : {...lens.coatings, k},
              ),
            ),
          ),
          note: 'any',
        ),
        section(
          'Photochromic',
          _Chips<Photochromic>(
            values: Photochromic.values,
            label: (p) => p.label,
            hint: (p) => p.hint,
            selected: (p) => lens.photochromic == p,
            onTap: (p) => set(lens.copyWith(photochromic: p)),
          ),
        ),
        section(
          'Tint',
          _Chips<LensTint>(
            values: LensTint.values,
            label: (t) => t.label,
            hint: (_) => null,
            selected: (t) => lens.tint == t,
            onTap: (t) => set(lens.copyWith(tint: t)),
          ),
        ),
        section(
          'Brand',
          _Chips<String>(
            values: [...brands, '+ Other'],
            label: (b) => b,
            hint: (_) => null,
            selected: (b) => lens.brand == b,
            onTap: (b) async {
              if (b == '+ Other') {
                final typed = await _askBrand(context, lens.brand);
                if (typed != null) set(lens.copyWith(brand: typed));
              } else {
                // Tapping the chosen brand again clears it.
                set(lens.copyWith(brand: lens.brand == b ? '' : b));
              }
            },
          ),
          note: 'optional',
        ),
        section(
          'For',
          ClaritySegmented<LensSide>(
            values: LensSide.values,
            selected: lens.side,
            label: (s) => s.label,
            onChanged: (s) => onChanged(lens.copyWith(side: s)),
          ),
        ),
      ],
    );
  }

  static Future<String?> _askBrand(BuildContext context, String current) {
    final controller = TextEditingController(text: kLensBrands.contains(current) ? '' : current);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Brand'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          inputFormatters: [LengthLimitingTextInputFormatter(30)],
          decoration: clarityField(ctx, label: 'Brand name'),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Use')),
        ],
      ),
    );
  }
}

/// A wrapping row of chips. The chosen ones are filled in ink; with [check],
/// several can be chosen and each shows a tick.
class _Chips<T> extends StatelessWidget {
  const _Chips({
    required this.values,
    required this.label,
    required this.hint,
    required this.selected,
    required this.onTap,
    this.check = false,
  });
  final List<T> values;
  final String Function(T) label;
  final String? Function(T) hint;
  final bool Function(T) selected;
  final ValueChanged<T> onTap;
  final bool check;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        for (final v in values)
          Builder(
            builder: (context) {
              final on = selected(v);
              final fg = on ? c.onInk : c.ink;
              final h = hint(v);
              return Semantics(
                button: true,
                selected: on,
                label: h == null ? label(v) : '${label(v)}, $h',
                excludeSemantics: true,
                child: Material(
                  color: on ? c.ink : c.field,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onTap(v),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (check && on) ...[
                            Icon(Icons.check_rounded, size: 15, color: fg),
                            const SizedBox(width: 5),
                          ],
                          Text(label(v), style: inter(14, fg, weight: on ? FontWeight.w600 : FontWeight.w500)),
                          if (h != null) ...[
                            const SizedBox(width: 5),
                            Text(
                              h,
                              style: inter(12, fg.withValues(alpha: on ? 0.7 : 0.55), weight: FontWeight.w500),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

/// A suggestion worked out from the power, under a row of chips.
class _Tip extends StatelessWidget {
  const _Tip(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.lightbulb_outline_rounded, size: 15, color: c.accentText),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text, style: inter(12.5, c.accentText, weight: FontWeight.w500, height: 1.4)),
          ),
        ],
      ),
    );
  }
}
