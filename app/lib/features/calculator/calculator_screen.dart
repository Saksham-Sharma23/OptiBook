import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/motion.dart';
import '../../core/format.dart';
import '../../core/optics.dart';
import '../../data/models/bill.dart' show BillItem, ItemCategory;
import '../../data/models/lens.dart';
import '../../data/models/prescription.dart';
import '../../data/models/shop.dart' show PriceItem, kMaxPriceItems;
import '../../data/providers.dart';
import '../../data/scan/rx_parser.dart';
import '../../data/scan/text_scanner.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart' show toast;
import '../../widgets/power_grid.dart';
import '../../widgets/scan_rx.dart';
import '../billing/bill_form_screen.dart' show OrderDraft;
import '../billing/payment_dialog.dart' show AmountField;
import '../orders/lens_order.dart';
import 'lens_picker.dart';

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

  /// The lens being worked out for this power (an experiment before New order).
  LensSpec _lens = const LensSpec();

  static String _norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// The price list's entry for this lens, by its name (one price per pair).
  PriceItem? _listed(List<PriceItem> list) {
    if (!_lens.complete) return null;
    final key = _norm(_lens.priceName);
    return list.where((i) => _norm(i.name) == key).firstOrNull;
  }

  /// Saves a pair price for this lens to the price list.
  Future<void> _addPrice() async {
    final list = ref.read(settingsProvider).value?.priceList ?? const <PriceItem>[];
    if (list.length >= kMaxPriceItems) {
      toast(context, 'The price list can have up to $kMaxPriceItems entries');
      return;
    }
    final amount = TextEditingController();
    final price = await showClaritySheet<double>(
      context,
      (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(ctx).bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle('Add to price list', subtitle: _lens.priceName),
            const SizedBox(height: 18),
            AmountField(controller: amount, label: 'Price for a pair', autofocus: true),
            const SizedBox(height: 20),
            ClarityButton(
              label: 'Save price',
              onPressed: () {
                final v = double.tryParse(amount.text.trim());
                if (v != null && v > 0) Navigator.pop(ctx, v);
              },
            ),
          ],
        ),
      ),
    );
    if (price == null || !mounted) return;
    final name = _lens.priceName;
    final next = [
      for (final i in list)
        if (_norm(i.name) != _norm(name)) i,
      PriceItem(name: name, category: ItemCategory.lens, price: price),
    ];
    await ref.read(settingsRepositoryProvider).savePriceList(next);
    if (mounted) toast(context, 'Added to your price list');
  }

  /// Opens New order with this power in "New power" and this lens as an item.
  void _startOrder(double? pairPrice) {
    final name = [_lens.priceName, if (_lens.side != LensSide.pair) _lens.side.label.toLowerCase()].join(' · ');
    context.push(
      '/bills/new',
      extra: OrderDraft(
        items: [
          BillItem(name: name, category: ItemCategory.lens, rate: pairPrice == null ? 0 : pairPrice * _lens.priceShare),
        ],
        right: _right,
        left: _left,
      ),
    );
  }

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
    final listed = _listed(ref.watch(settingsProvider).value?.priceList ?? const []);
    final price = listed == null ? null : listed.price * _lens.priceShare;
    final changed = hasInput || _lens.complete || _lens.coatings.isNotEmpty || _lens.brand.isNotEmpty;

    return ClarityPage(
      title: 'Power calculator',
      actions: [
        if (changed)
          TopBarButton(
            label: 'Reset',
            onPressed: () => setState(() {
              _right = const EyePower();
              _left = const EyePower();
              _scan = null;
              _scanned = {};
              _lens = const LensSpec();
            }),
          ),
      ],
      bottom: !_lens.complete
          ? null
          : Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        price == null ? '₹ —' : money(price),
                        style: inter(
                          21,
                          c.ink,
                          weight: FontWeight.w600,
                          spacing: -0.4,
                        ).copyWith(fontFeatures: clarityTabular),
                      ),
                      Text(
                        price == null ? 'no price yet' : (_lens.side == LensSide.pair ? 'per pair' : 'one lens'),
                        style: inter(13, c.secondary, weight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 170,
                  child: ClarityButton(label: 'Start an order', onPressed: () => _startOrder(listed?.price)),
                ),
              ],
            ),
      children: [
        Text(
          'Transposition, reading power and spherical equivalent, and the lens that suits it.',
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
        const ClaritySectionLabel('Lens'),
        LensPicker(lens: _lens, right: _right, left: _left, onChanged: (l) => setState(() => _lens = l)),
        const ClaritySectionLabel('Your lens'),
        _LensSummary(lens: _lens, price: price, onAddPrice: _addPrice),
        if (_lens.complete)
          const ClarityFootnote(
            'How it reads on a bill and on the lab slip. “Start an order” carries this power and lens into New order.',
          ),
        if (hasCyl) _supplierForm(),
        if (hasCyl)
          _result(
            'Transposed',
            'Same lens written with the opposite cylinder sign: SPH + CYL, −CYL, axis ± 90°.',
            PowerTable(right: Optics.transpose(_right), left: Optics.transpose(_left)),
            1,
          ),
        if (hasAdd)
          _result(
            'Reading power',
            'Distance SPH + ADD. Use for single-vision reading glasses.',
            PowerTable(right: Optics.nearPower(_right), left: Optics.nearPower(_left)),
            2,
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
            3,
          ),
      ],
    );
  }

  /// The power as a supplier stocks it (FR-CALC-04, BR-RX-07), with what changed.
  Widget _supplierForm() {
    final c = Clarity.of(context);
    final notes = lensOrderNotes(_right, _left);
    return _result(
      'Order from supplier as',
      'Stock lenses are labelled with SPH and CYL of the same sign. A power written with opposite signs '
          'is transposed to that form; a cross power has none and goes in minus-cylinder form.',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PowerTable(right: Optics.supplierForm(_right).power, left: Optics.supplierForm(_left).power),
          Divider(height: 22, thickness: 1, color: c.hairline),
          if (notes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text('Goes as written: no change needed.', style: inter(14, c.secondary, height: 1.4)),
            )
          else
            for (final n in notes)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                child: Text(n, style: inter(14, c.accentText, height: 1.4).copyWith(fontFeatures: clarityTabular)),
              ),
        ],
      ),
      0,
    );
  }
}

/// The lens in words, and its price from the price list (or a way to add one).
class _LensSummary extends StatelessWidget {
  const _LensSummary({required this.lens, required this.price, required this.onAddPrice});
  final LensSpec lens;

  /// For this lens (half a pair's price for one side); null when not on the price list.
  final double? price;
  final VoidCallback onAddPrice;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    if (!lens.complete) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
        child: Text(
          'Choose a design and a material to see the lens and its price.',
          style: inter(15, c.secondary, height: 1.4),
        ),
      );
    }
    final extras = [
      if (lens.photochromic == Photochromic.none) 'no photochromic',
      if (lens.tint == LensTint.none) 'no tint',
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(lens.title, style: inter(17, c.ink, weight: FontWeight.w600, height: 1.35)),
          const SizedBox(height: 3),
          Text([lens.details, ...extras].join(' · '), style: inter(14, c.secondary)),
          Divider(height: 26, thickness: 1, color: c.hairline),
          if (price != null)
            Row(
              children: [
                Icon(Icons.check_rounded, size: 16, color: c.paid),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('From your price list', style: inter(13.5, c.paid, weight: FontWeight.w600)),
                ),
                Text(
                  money(price!),
                  style: inter(
                    22,
                    c.ink,
                    weight: FontWeight.w700,
                    spacing: -0.4,
                  ).copyWith(fontFeatures: clarityTabular),
                ),
              ],
            )
          else
            Row(
              children: [
                Expanded(child: Text('Not in your price list yet', style: inter(13.5, c.secondary, height: 1.35))),
                TextButton(
                  onPressed: onAddPrice,
                  style: TextButton.styleFrom(
                    backgroundColor: c.accentSoft,
                    foregroundColor: c.accentText,
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: const StadiumBorder(),
                    textStyle: inter(14, c.accentText, weight: FontWeight.w600),
                  ),
                  child: const Text('+ Add price'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
