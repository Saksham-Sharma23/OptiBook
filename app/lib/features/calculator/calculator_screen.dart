import 'package:material_ui/material_ui.dart';

import '../../core/motion.dart';
import '../../core/optics.dart';
import '../../core/theme.dart';
import '../../data/models/prescription.dart';
import '../../widgets/common.dart';
import '../../widgets/power_grid.dart';

/// Lens power calculator: transposition, reading power, spherical equivalent.
class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({super.key});

  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  EyePower _right = const EyePower();
  EyePower _left = const EyePower();

  String _se(EyePower p) {
    final v = Optics.sphericalEquivalent(p);
    return v == null ? '—' : Optics.power(v);
  }

  Widget _result(String title, String caption, Widget child, int index) => FadeSlideIn(
        key: ValueKey(title),
        index: index,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionLabel(title),
            Panel(padding: const EdgeInsets.fromLTRB(Space.md, Space.lg, Space.md, Space.md), child: child),
            Padding(
              padding: const EdgeInsets.only(top: Space.sm, left: Space.xs),
              child: Text(caption, style: context.text.bodySmall),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final hasInput = !_right.isEmpty || !_left.isEmpty;
    final hasCyl = (_right.cyl ?? 0) != 0 || (_left.cyl ?? 0) != 0;
    final hasAdd = _right.add != null || _left.add != null;

    return PageScaffold(
      title: 'Power calculator',
      large: false,
      actions: [
        if (hasInput)
          TextButton(
            onPressed: () => setState(() {
              _right = const EyePower();
              _left = const EyePower();
            }),
            child: const Text('Reset'),
          ),
      ],
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          sliver: SliverList.list(
            children: [
              const SectionLabel('Enter power', top: 0),
              Panel(
                padding: const EdgeInsets.fromLTRB(Space.md, Space.lg, Space.md, Space.xs),
                child: PowerGridEditor(
                  right: _right,
                  left: _left,
                  onRightChanged: (p) => setState(() => _right = p),
                  onLeftChanged: (p) => setState(() => _left = p),
                ),
              ),
              if (!hasInput)
                const EmptyState(
                  icon: Icons.calculate_outlined,
                  title: 'Tap a box to begin',
                  message: 'Results appear here as soon as you enter SPH, CYL, AXIS or ADD.',
                ),
              if (hasCyl)
                _result(
                  'Transposed',
                  'Same lens written with the opposite cylinder sign: SPH + CYL, −CYL, axis ± 90°.',
                  PowerTable(right: Optics.transpose(_right), left: Optics.transpose(_left)),
                  0,
                ),
              if (hasAdd)
                _result(
                  'Reading power',
                  'Distance SPH + ADD. Use for single-vision reading glasses.',
                  PowerTable(right: Optics.nearPower(_right), left: Optics.nearPower(_left)),
                  1,
                ),
              if (hasInput)
                _result(
                  'Spherical equivalent',
                  'SPH + CYL ÷ 2, rounded to 0.25. Useful when choosing spherical contact lenses.',
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.xs),
                    child: Column(
                      children: [
                        KeyValue('Right (OD)', _se(_right), strong: true),
                        KeyValue('Left (OS)', _se(_left), strong: true),
                      ],
                    ),
                  ),
                  2,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
