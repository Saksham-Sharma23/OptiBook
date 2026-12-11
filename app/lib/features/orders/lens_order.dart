import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/motion.dart';
import '../../core/optics.dart';
import '../../data/models/bill.dart';
import '../../data/models/prescription.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart';
import '../../widgets/contact_actions.dart';
import '../billing/payment_dialog.dart' show FieldCaption;

// Ordering an order's lenses from a supplier (FR-ORD-18, BR-RX-07): the power in
// the form stock lenses are labelled with, as a message for WhatsApp or to copy.
// Nothing is saved: the prescription stays as the doctor wrote it.

/// What the lenses are for, when the prescription has an ADD.
enum LensOrderFor {
  withAdd('With ADD', 'KT, bifocal or progressive: the distance power and the ADD.'),
  reading('Reading', 'Single-vision reading glasses: SPH + ADD, no ADD on the lens.'),
  distance('Distance', 'Single vision for distance: the ADD is left out.');

  const LensOrderFor(this.label, this.hint);
  final String label;
  final String hint;
}

typedef SupplierLens = ({EyePower power, bool transposed, bool cross});

bool _hasPower(EyePower p) => p.sph != null || p.cyl != null || p.add != null;

/// One eye's lens as the supplier stocks it, for [mode]; null when the eye has no power.
SupplierLens? supplierLens(EyePower eye, LensOrderFor mode) {
  if (!_hasPower(eye)) return null;
  final base = switch (mode) {
    LensOrderFor.withAdd => eye,
    LensOrderFor.reading => Optics.nearPower(eye).copyWith(add: () => null),
    LensOrderFor.distance => eye.copyWith(add: () => null),
  };
  return Optics.supplierForm(EyePower(sph: base.sph, cyl: base.cyl, axis: base.axis, add: base.add));
}

bool _hasCyl(EyePower p) => p.cyl != null && p.cyl != 0;

/// "+0.75 / +0.50 × 180  Add +2.25", "-2.00", or "Plano".
String lensPowerText(EyePower p) {
  final sph = p.sph ?? 0;
  return [
    if (_hasCyl(p))
      '${Optics.power(sph)} / ${Optics.power(p.cyl)} × ${p.axis ?? '?'}'
    else
      sph == 0 ? 'Plano' : Optics.power(sph),
    if (p.add != null) 'Add ${Optics.power(p.add)}',
  ].join('  ');
}

bool _near(double? a, double? b) => ((a ?? 0) - (b ?? 0)).abs() < 0.001;

bool _sameLens(EyePower a, EyePower b) =>
    _near(a.sph, b.sph) &&
    _near(a.cyl, b.cyl) &&
    (!_hasCyl(a) || a.axis == b.axis) &&
    (a.add == null) == (b.add == null) &&
    _near(a.add, b.add);

/// The message for the supplier: the order number, the lenses, and the power in
/// stock form. Both eyes alike are one pair; otherwise each eye is its own line.
/// No prices and nothing about the customer.
String lensOrderMessage({
  required String orderNo,
  required List<String> lenses,
  required EyePower right,
  required EyePower left,
  LensOrderFor mode = LensOrderFor.withAdd,
}) {
  final r = supplierLens(right, mode);
  final l = supplierLens(left, mode);
  String line(String eye, SupplierLens s, [String extra = '']) =>
      '$eye: ${lensPowerText(s.power)}${s.cross ? ' (cross)' : ''}$extra';
  return [
    if (orderNo.isEmpty || isTemporaryNumber(orderNo)) 'Lens order' else 'Lens order · $orderNo',
    if (lenses.isEmpty) 'Lens' else ...lenses,
    if (mode == LensOrderFor.reading) 'Single vision, for reading',
    '',
    if (r != null && l != null && _sameLens(r.power, l.power))
      line('Both eyes', r, ' (1 pair)')
    else ...[
      if (r != null) line('R', r),
      if (l != null) line('L', l),
    ],
  ].join('\n');
}

/// What the shop should know about the lenses as ordered: a transposed lens is
/// fitted at the new axis; a cross power is often made to order.
List<String> lensOrderNotes(EyePower right, EyePower left, [LensOrderFor mode = LensOrderFor.withAdd]) {
  final notes = <String>[];
  for (final (name, eye) in [('Right', right), ('Left', left)]) {
    final s = supplierLens(eye, mode);
    if (s == null) continue;
    if (_hasCyl(s.power) && s.power.axis == null) notes.add('$name: the prescription has no axis for its cylinder.');
    if (s.transposed) {
      notes.add(
        s.power.axis == null
            ? '$name: ordered transposed (SPH + CYL, −CYL, axis ± 90°). It is the same lens.'
            : '$name: ordered transposed. Fit it at ${s.power.axis}°, not ${eye.axis}°. It is the same lens.',
      );
    }
    if (s.cross) {
      notes.add('$name: cross power, one direction plus and the other minus. Suppliers often make it to order.');
    }
  }
  return notes;
}

/// One line for the order page when the lenses go in a different form from the
/// prescription. The page doesn't know which lens the shop will order, so with an ADD
/// it covers both forms: distance (and KT / progressive, which share its SPH and CYL)
/// and Reading (SPH + ADD), which can transpose differently.
/// - No ADD: "R orders as +0.75 / +0.50 × 180, fit at 180°".
/// - With an ADD, every lens goes transposed: "R goes transposed, fit at 180°".
/// - With an ADD, it depends on the lens: "R: the fit axis depends on the lens, see Order lenses".
/// Null when every eye goes as written for every lens.
String? lensOrderNote(EyePower right, EyePower left) {
  final parts = <String>[];
  for (final (eye, p) in [('R', right), ('L', left)]) {
    final forms = [
      for (final mode in [LensOrderFor.distance, if (p.add != null) LensOrderFor.reading]) supplierLens(p, mode),
    ].whereType<SupplierLens>().toList();
    if (forms.isEmpty) continue;
    final transposed = forms.where((f) => f.transposed).length;
    final cross = forms.where((f) => f.cross).length;
    if (transposed > 0 && transposed < forms.length) {
      parts.add(
        cross > 0
            ? '$eye: the fit axis depends on the lens, and it is a cross power for some lenses; see Order lenses'
            : '$eye: the fit axis depends on the lens, see Order lenses',
      );
      continue;
    }
    if (transposed > 0) {
      final f = forms.first.power;
      final fit = f.axis == null ? '' : ', fit at ${f.axis}°';
      parts.add(forms.length == 1 ? '$eye orders as ${lensPowerText(f)}$fit' : '$eye goes transposed$fit');
    }
    if (cross == forms.length) {
      parts.add('$eye is a cross power');
    } else if (cross > 0) {
      parts.add('$eye is a cross power for some lenses, see Order lenses');
    }
  }
  return parts.isEmpty ? null : parts.join(' · ');
}

/// True when an eye has a power to order (vision alone is not a lens).
bool hasLensPower(Prescription rx) => _hasPower(rx.right) || _hasPower(rx.left);

/// Opens the lens order for [bill], made to [rx].
Future<void> showLensOrderSheet(BuildContext context, {required Bill bill, required Prescription rx}) =>
    showClaritySheet<void>(context, (_) => LensOrderSheet(bill: bill, rx: rx));

class LensOrderSheet extends StatefulWidget {
  const LensOrderSheet({super.key, required this.bill, required this.rx});
  final Bill bill;
  final Prescription rx;

  @override
  State<LensOrderSheet> createState() => _LensOrderSheetState();
}

class _LensOrderSheetState extends State<LensOrderSheet> {
  var _mode = LensOrderFor.withAdd;

  bool get _hasAdd => widget.rx.right.add != null || widget.rx.left.add != null;

  Future<void> _copy(String message) async {
    await Clipboard.setData(ClipboardData(text: message));
    Motion.tick();
    if (mounted) toast(context, 'Lens order copied');
  }

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final rx = widget.rx;
    final mode = _hasAdd ? _mode : LensOrderFor.withAdd;
    final message = lensOrderMessage(
      orderNo: widget.bill.billNo,
      lenses: [
        for (final i in widget.bill.items)
          if (i.category == ItemCategory.lens) i.name,
      ],
      right: rx.right,
      left: rx.left,
      mode: mode,
    );
    final notes = lensOrderNotes(rx.right, rx.left, mode);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetTitle(
              'Order lenses',
              subtitle: 'In the form your supplier stocks. The prescription stays as written.',
            ),
            if (_hasAdd) ...[
              const SizedBox(height: 18),
              const FieldCaption('Lenses for'),
              ClaritySegmented<LensOrderFor>(
                values: LensOrderFor.values,
                selected: _mode,
                label: (m) => m.label,
                onChanged: (m) => setState(() => _mode = m),
              ),
              ClarityFootnote(_mode.hint),
            ],
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(14)),
              child: SelectableText(
                message,
                style: inter(15.5, c.ink, height: 1.5).copyWith(fontFeatures: clarityTabular),
              ),
            ),
            for (final n in notes) ...[const SizedBox(height: 10), ClarityNotice(text: n)],
            const SizedBox(height: 22),
            ClarityButton(label: 'Send on WhatsApp', onPressed: () => shareOnWhatsApp(context, message)),
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => _copy(message),
              style: TextButton.styleFrom(
                foregroundColor: c.accentText,
                minimumSize: const Size.fromHeight(48),
                textStyle: inter(16, c.accentText, weight: FontWeight.w600),
              ),
              child: const Text('Copy'),
            ),
          ],
        ),
      ),
    );
  }
}
