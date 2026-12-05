import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion.dart';
import '../../core/optics.dart';
import '../../core/theme.dart';
import '../../data/models/prescription.dart';
import '../../data/scan/rx_parser.dart';
import '../../data/scan/text_scanner.dart';
import '../../widgets/common.dart';
import '../../widgets/power_grid.dart';
import '../../widgets/scan_rx.dart';

/// Lens power calculator: transposition, reading power, spherical equivalent.
class CalculatorScreen extends ConsumerStatefulWidget {
  const CalculatorScreen({super.key});

  @override
  ConsumerState<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends ConsumerState<CalculatorScreen> {
  EyePower _right = const EyePower();
  EyePower _left = const EyePower();
  RxScan? _scan;
  Set<String> _scanned = {};

  /// Fills the grid from a photo of a slip (the photo isn't kept here).
  Future<void> _scanSlip() async {
    final slip = await pickAndScan(context, ref);
    if (slip == null || !mounted) return;
    if (slip.scan.powerCount == 0) {
      toast(context, 'Couldn’t find the power on this photo.');
      return;
    }
    Motion.confirm();
    setState(() {
      _right = mergeScan(const EyePower(), slip.scan, 'right');
      _left = mergeScan(const EyePower(), slip.scan, 'left');
      _scan = slip.scan;
      _scanned = {...slip.scan.filled};
    });
  }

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
        if (ref.read(textScannerProvider).available)
          IconButton(
            tooltip: 'Scan prescription',
            onPressed: _scanSlip,
            icon: const Icon(Icons.document_scanner_outlined),
          ),
        if (hasInput)
          TextButton(
            onPressed: () => setState(() {
              _right = const EyePower();
              _left = const EyePower();
              _scan = null;
              _scanned = {};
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
              if (_scan != null && _scanned.isNotEmpty) ...[
                ScanNote(scan: _scan!),
                const SizedBox(height: Space.md),
              ],
              Panel(
                padding: const EdgeInsets.fromLTRB(Space.md, Space.lg, Space.md, Space.xs),
                child: PowerGridEditor(
                  right: _right,
                  left: _left,
                  highlighted: _scanned,
                  onRightChanged: (p) => setState(() {
                    _scanned = uncheckEdited(_scanned, 'right', _right, p);
                    _right = p;
                  }),
                  onLeftChanged: (p) => setState(() {
                    _scanned = uncheckEdited(_scanned, 'left', _left, p);
                    _left = p;
                  }),
                ),
              ),
              if (!hasInput)
                const EmptyState(
                  icon: Icons.calculate_outlined,
                  title: 'Tap a box to begin',
                  message: 'Results appear here as soon as you enter SPH, CYL, AXIS or ADD, or scan a slip with the button at the top.',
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
