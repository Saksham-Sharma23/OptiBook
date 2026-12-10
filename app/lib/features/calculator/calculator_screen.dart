import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/motion.dart';
import '../../core/optics.dart';
import '../../data/models/prescription.dart';
import '../../data/scan/rx_parser.dart';
import '../../data/scan/text_scanner.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart' show toast;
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

  Widget _result(String title, String caption, Widget child, int index) {
    final c = Clarity.of(context);
    return FadeSlideIn(
      key: ValueKey(title),
      index: index,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClaritySectionLabel(title),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
            decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
            child: child,
          ),
          ClarityFootnote(caption),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final hasInput = !_right.isEmpty || !_left.isEmpty;
    final hasCyl = (_right.cyl ?? 0) != 0 || (_left.cyl ?? 0) != 0;
    final hasAdd = _right.add != null || _left.add != null;
    final scanner = ref.read(textScannerProvider).available;

    return ClarityPage(
      title: 'Power calculator',
      actions: [
        if (hasInput)
          TopBarButton(
            label: 'Reset',
            onPressed: () => setState(() {
              _right = const EyePower();
              _left = const EyePower();
              _scan = null;
              _scanned = {};
            }),
          ),
      ],
      children: [
        Text(
          'Transposition, reading power and spherical equivalent, worked out as you type.',
          style: inter(15, c.secondary, height: 1.45),
        ),
        ClaritySectionLabel(
          'Enter power',
          top: 20,
          trailing: !scanner
              ? null
              : TextButton.icon(
                  onPressed: _scanSlip,
                  style: TextButton.styleFrom(
                    foregroundColor: c.accentText,
                    minimumSize: const Size(0, 30),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: inter(14, c.accentText, weight: FontWeight.w600),
                  ),
                  icon: const Icon(Icons.document_scanner_outlined, size: 18),
                  label: const Text('Scan slip', semanticsLabel: 'Scan prescription'),
                ),
        ),
        if (_scan != null && _scanned.isNotEmpty) ...[ScanNote(scan: _scan!), const SizedBox(height: 10)],
        Container(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 6),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(20)),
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
        if (!hasInput) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
            child: Column(
              children: [
                IconTile(
                  icon: Icon(Icons.calculate_outlined, color: c.accentText, size: 22),
                  color: c.accentSoft,
                  size: 44,
                ),
                const SizedBox(height: 10),
                Text('Tap a box to begin', style: inter(16, c.ink, weight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(
                  'Results appear here as soon as you enter SPH, CYL, AXIS or ADD'
                  '${scanner ? ', or scan a slip.' : '.'}',
                  textAlign: TextAlign.center,
                  style: inter(14, c.secondary, height: 1.4),
                ),
              ],
            ),
          ),
        ],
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
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                children: [
                  ClarityKeyValue('Right (OD)', _se(_right), strong: true),
                  ClarityKeyValue('Left (OS)', _se(_left), strong: true),
                ],
              ),
            ),
            2,
          ),
      ],
    );
  }
}
