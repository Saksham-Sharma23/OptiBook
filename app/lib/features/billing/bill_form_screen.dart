import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/optics.dart';
import '../../data/models/bill.dart';
import '../../data/models/customer.dart';
import '../../data/models/prescription.dart';
import '../../data/photos/photo_sync.dart';
import '../../data/providers.dart';
import '../../data/scan/rx_parser.dart';
import '../../data/scan/text_scanner.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart';
import '../../widgets/customer_entry.dart';
import '../../widgets/photos.dart';
import '../../widgets/power_grid.dart';
import '../../widgets/scan_rx.dart';
import 'payment_dialog.dart';

/// Where an order's eye power comes from.
enum _Power {
  /// One of the customer's saved prescriptions (the latest unless another is picked).
  saved,

  /// Typed in on this form; saved as a new prescription with the order.
  entered,

  /// None: a frame only, sunglasses, a repair.
  none,
}

/// What a new order can start with: items and a power, e.g. from the power
/// calculator's lens picker.
class OrderDraft {
  const OrderDraft({this.items = const [], this.right = const EyePower(), this.left = const EyePower()});
  final List<BillItem> items;
  final EyePower right;
  final EyePower left;
}

/// New order (optionally for a customer / prescription) or edit [billId]. An
/// order is stored as a bill: the same record is printed or shared as the bill.
class BillFormScreen extends ConsumerStatefulWidget {
  const BillFormScreen({super.key, this.billId, this.customerId, this.prescriptionId, this.draft});
  final String? billId;
  final String? customerId;
  final String? prescriptionId;

  /// Items and a power to start a new order with.
  final OrderDraft? draft;

  @override
  ConsumerState<BillFormScreen> createState() => _BillFormScreenState();
}

class _BillFormScreenState extends ConsumerState<BillFormScreen> {
  Bill? _existing;
  final _entry = CustomerEntryController();

  /// The saved customer last shown, so a different one clears the linked prescription.
  String? _linkedId;

  /// The order number a new order will most likely get, shown in the header.
  String? _nextNo;

  // Eye power: see [_Power]. [_rxPick] is a saved prescription picked by hand
  // (null means the customer's latest).
  _Power _power = _Power.saved;
  String? _rxPick;
  EyePower _right = const EyePower();
  EyePower _left = const EyePower();
  RxSource _source = RxSource.inShop;
  final _ipd = TextEditingController();

  /// Photos of the prescription slip, kept with the new prescription and backed
  /// up to Google Drive like any prescription photo.
  List<String> _photos = [];

  /// The last slip scanned, and the boxes it filled that haven't been checked yet.
  RxScan? _scan;
  Set<String> _scanned = {};

  DateTime _date = DateTime.now();
  final List<BillItem> _items = [];
  DiscountType _discountType = DiscountType.flat;
  final _discount = TextEditingController();

  /// The order's amount when it's given as one figure instead of items (see [_quickItems]).
  final _amount = TextEditingController();
  final List<Payment> _payments = [];
  OrderStatus _status = OrderStatus.ordered;
  DateTime? _delivery = DateTime.now().add(const Duration(days: 4));
  List<String> _allTerms = [];
  final Set<String> _terms = {};
  final _notes = TextEditingController();
  bool _loading = true;
  bool _saving = false;

  /// Set once initState is over: until then the first frame hasn't been built, and
  /// a form filled from what's already loaded needs no setState.
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _load();
    _started = true;
  }

  /// Fills the form. What the app already has loaded is used as it is (the shop's
  /// settings, and the order and customer the form was opened from), so the form
  /// usually opens at once without waiting for the network; only what's missing is
  /// read. The next order number is looked up afterwards, without holding the form.
  Future<void> _load() async {
    // Read repositories before any await: the screen may close mid-load.
    final bills = ref.read(billRepositoryProvider);
    final customers = ref.read(customerRepositoryProvider);
    final settings = ref.loaded(settingsProvider) ?? await ref.read(settingsRepositoryProvider).get();
    if (!mounted) return;
    _allTerms = [...settings.terms];
    if (widget.billId != null) {
      final b = ref.loaded(billProvider(widget.billId!)) ?? await bills.get(widget.billId!);
      if (!mounted) return;
      if (b != null) {
        _existing = b;
        _entry.linkSoon(
          id: b.customerId,
          name: b.customerName,
          mobile: b.customerMobile,
          known: ref.loaded<Customer?>(customerProvider(b.customerId)),
          load: () => customers.get(b.customerId),
        );
        _rxPick = b.prescriptionId;
        _power = b.prescriptionId == null ? _Power.none : _Power.saved;
        _date = b.date;
        // An order saved from the amount alone opens with the amount back in its row.
        if (b.items.length == 1 && _isQuickItem(b.items.single)) {
          _amount.text = _plain(b.items.single.rate);
        } else {
          _items.addAll(b.items);
        }
        _discountType = b.discountType;
        _discount.text = b.discountValue == 0 ? '' : b.discountValue.toStringAsFixed(b.discountValue % 1 == 0 ? 0 : 2);
        _payments.addAll(b.payments);
        _status = b.status;
        _delivery = b.deliveryDate;
        _terms.addAll(b.terms);
        for (final t in b.terms) {
          if (!_allTerms.contains(t)) _allTerms.add(t);
        }
        _notes.text = b.notes;
      }
    } else {
      // A new order starts with every term switched off: the shop switches on the
      // ones that apply to this order (FR-ORD-10).
      if (widget.customerId != null) {
        final c = ref.loaded(customerProvider(widget.customerId!)) ?? await customers.get(widget.customerId!);
        if (!mounted) return;
        if (c != null) _entry.link(c);
      }
      _rxPick = widget.prescriptionId;
      if (widget.draft case final d?) {
        _items.addAll(d.items);
        if (!d.right.isEmpty || !d.left.isEmpty) {
          _power = _Power.entered;
          _right = d.right;
          _left = d.left;
        }
      }
      unawaited(
        bills.previewNextNumber().then((n) {
          if (mounted && n != null) setState(() => _nextNo = n);
        }),
      );
    }
    if (!mounted) return;
    _linkedId = _entry.linked?.id;
    _entry.addListener(_customerChanged);
    if (_started) {
      setState(() => _loading = false);
    } else {
      _loading = false; // still in initState: the first frame shows the form
    }
    _initial = _signature();
  }

  /// The form's contents when it opened, to tell whether anything changed since.
  String? _initial;
  // Without the linked prescription, which follows from the eye power choice
  // (and the customer's prescriptions arriving must not count as a change).
  String _signature() => jsonEncode({
    ..._draft().toMap()..remove('prescriptionId'),
    'customer': _entry.signature,
    'power': [_power.name, _rxPick, _right.toMap(), _left.toMap(), _source.name, _ipd.text.trim(), _photos],
  });

  /// Rebuilds the form only when a different customer is linked: their saved
  /// prescriptions and earlier dues depend on it. Typing a name or number changes
  /// nothing else here (the customer card redraws itself), so the whole form,
  /// power grid and items included, no longer rebuilds on every key press.
  void _customerChanged() {
    final id = _entry.linked?.id;
    if (id == _linkedId) return;
    _linkedId = id;
    _rxPick = null; // a prescription belongs to one customer
    if (mounted) setState(() {});
  }

  bool _hasChanges() => _initial != null && _signature() != _initial;

  @override
  void dispose() {
    _entry.dispose();
    _discount.dispose();
    _amount.dispose();
    _notes.dispose();
    _ipd.dispose();
    super.dispose();
  }

  /// The linked customer's saved prescriptions, newest first (empty for a new
  /// customer). Read here; [build] watches them, so the screen follows changes.
  AsyncValue<List<Prescription>> _savedRxs() {
    final c = _entry.linked;
    return c == null ? const AsyncData([]) : ref.read(customerPrescriptionsProvider(c.id));
  }

  /// The saved prescription the order uses when [_Power.saved] is chosen.
  Prescription? _savedRx() {
    final rxs = _savedRxs().value ?? const <Prescription>[];
    return rxs.where((r) => r.id == _rxPick).firstOrNull ?? (_rxPick == null ? rxs.firstOrNull : null);
  }

  /// The choice in effect: "saved" needs a saved prescription to point at.
  _Power _powerNow() {
    if (_power != _Power.saved) return _power;
    final rxs = _savedRxs();
    if (rxs.isLoading && !rxs.hasValue) return _Power.saved;
    return (rxs.value ?? const []).isEmpty ? _Power.entered : _Power.saved;
  }

  /// What the bill line is called when the order is given as one amount.
  static const _quickItemName = 'Spectacles';

  static bool _isQuickItem(BillItem i) => i.name == _quickItemName && i.qty == 1 && i.category == ItemCategory.frame;

  static String _plain(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 2);

  /// The amount typed beside the customer, as the order's one line, while there
  /// are no items. Items, once added, are the order instead.
  List<BillItem> _quickItems() {
    final v = double.tryParse(_amount.text.trim()) ?? 0;
    return v <= 0 ? const [] : [BillItem(name: _quickItemName, category: ItemCategory.frame, qty: 1, rate: v)];
  }

  /// The order's amount, under the customer's name and mobile: typed while there
  /// are no items, the items' total once there are.
  Widget _amountRow(Bill bill) {
    final cl = Clarity.of(context);
    if (_items.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
        child: Row(
          children: [
            Expanded(child: Text('Amount', style: inter(16, cl.secondary))),
            Text(
              money(bill.subtotal),
              style: inter(16, cl.ink, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
            ),
            const SizedBox(width: 8),
            Text('from items', style: inter(13, cl.secondary)),
          ],
        ),
      );
    }
    const none = InputBorder.none;
    return TextField(
      controller: _amount,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.done,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
        LengthLimitingTextInputFormatter(11),
      ],
      style: inter(16, cl.ink, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: 'Amount',
        prefixText: '₹  ',
        helperText: 'Or add items below for a detailed bill',
        filled: false,
        isDense: true,
        contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        border: none,
        enabledBorder: none,
        focusedBorder: none,
      ),
    );
  }

  Bill _draft() {
    final c = _entry.current;
    return (_existing ??
            Bill(id: '', billNo: '', customerId: c.id, customerName: c.name, customerMobile: c.mobile, date: _date))
        .copyWith(
          customerId: c.id,
          customerName: c.name,
          customerMobile: c.mobile,
          prescriptionId: () => _powerNow() == _Power.saved ? _savedRx()?.id : null,
          date: _date,
          items: _items.isNotEmpty ? List.of(_items) : _quickItems(),
          discountType: _discountType,
          discountValue: double.tryParse(_discount.text.trim()) ?? 0,
          payments: List.of(_payments),
          status: _status,
          deliveryDate: () => _delivery,
          terms: _allTerms.where(_terms.contains).toList(),
          notes: _notes.text.trim(),
        );
  }

  Future<void> _editItem([int? index]) async {
    if (index == null && _items.length >= kMaxBillItems) {
      toast(context, 'An order can have up to $kMaxBillItems items');
      return;
    }
    final item = await showClaritySheet<BillItem>(
      context,
      (_) => _ItemSheet(initial: index == null ? null : _items[index]),
    );
    if (item == null) return;
    setState(() {
      if (index == null) {
        _items.add(item);
        _amount.clear(); // the items are the order now
      } else {
        _items[index] = item;
      }
    });
  }

  Future<void> _addPayment() async {
    if (_payments.length >= kMaxBillPayments) {
      toast(context, 'An order can have up to $kMaxBillPayments payments');
      return;
    }
    final p = await askPayment(
      context,
      suggested: _draft().balance,
      title: _payments.isEmpty ? 'Advance received' : 'Add payment',
    );
    if (p != null) setState(() => _payments.add(p));
  }

  Future<void> _pickDelivery() async {
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDate: _delivery ?? DateTime.now(),
    );
    if (d != null) setState(() => _delivery = d);
  }

  Future<void> _save() async {
    final problem = _entry.problem;
    if (problem != null) {
      toast(context, problem);
      return;
    }
    // Only the customer's name is needed. No items or price yet is fine (they
    // can be added when known), and an empty power grid just means no
    // prescription is saved with the order.
    final power0 = _powerNow();
    final power = power0 == _Power.entered && _right.isEmpty && _left.isEmpty && _photos.isEmpty ? _Power.none : power0;
    final draft = _draft();
    if (draft.total > kMaxBillTotal) {
      toast(context, 'The total is too large. Check the prices and quantities.');
      return;
    }
    if (draft.balance < -0.009) {
      toast(context, 'Payments are more than the bill total. Remove or reduce a payment.');
      return;
    }
    // Unusual power values are pointed out under the grid while typing, not
    // asked about again here.
    final ipd = double.tryParse(_ipd.text.trim());
    final customers = ref.read(customerRepositoryProvider);
    final rxRepo = ref.read(prescriptionRepositoryProvider);
    final bills = ref.read(billRepositoryProvider);
    if (!await confirmNewCustomer(context, _entry, customers) || !mounted) return;
    setState(() => _saving = true);
    try {
      // A customer typed on this form is created now, then the order is made out to them.
      await _entry.saveIfNew(customers);
      var rxId = power == _Power.saved ? _savedRx()?.id : null;
      if (power == _Power.entered) {
        // The power typed here is kept as the customer's prescription, like
        // one made on its own, and the order points to it.
        final c = _entry.current;
        final rx = await rxRepo.save(
          Prescription(
            id: '',
            rxNo: '',
            customerId: c.id,
            customerName: c.name,
            customerMobile: c.mobile,
            date: _date,
            source: _source,
            right: _right,
            left: _left,
            ipdDistance: ipd,
            photoPaths: _photos,
          ),
        );
        rxId = rx.id;
        // Its photos go to the owner's Google Drive in the background.
        if (_photos.isNotEmpty) unawaited(ref.read(photoSyncProvider.notifier).enqueue(rx));
        // Saving again after a failure below reuses it instead of making another.
        if (mounted) {
          setState(() {
            _power = _Power.saved;
            _rxPick = rx.id;
          });
        }
      }
      // An edit sends only what changed since the form opened (see BillPatch).
      final saved = await bills.save(_draft().copyWith(prescriptionId: () => rxId), original: _existing);
      if (!mounted) return;
      Motion.confirm();
      // A new order's permanent number arrives a moment later (shown on its page).
      toast(
        context,
        _existing != null
            ? 'Changes saved'
            : (saved.hasTemporaryNumber ? 'Order saved' : 'Order ${saved.billNo} saved'),
      );
      if (_existing == null) {
        context.pushReplacement('/bills/${saved.id}');
      } else {
        context.pop();
      }
    } catch (e) {
      if (mounted) toast(context, 'Couldn’t save the order. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Reads the power from a photo of the slip, keeps the photo, and highlights
  /// what it filled for the person to check (as on the prescription form).
  Future<void> _scanSlip() async {
    final slip = await pickAndScan(context, ref);
    if (slip == null || !mounted) return;
    if (_photos.length < 20) {
      try {
        final stored = await ref.read(photoStoreProvider).store(slip.path);
        setState(() => _photos = [..._photos, stored]);
      } catch (_) {
        // The power can still be used without the photo.
      }
    }
    if (!mounted) return;
    final s = slip.scan;
    if (s.isEmpty) {
      toast(context, 'Couldn’t find the power on this photo. It’s attached; please enter the power by hand.');
      return;
    }
    if (!_right.isEmpty || !_left.isEmpty) {
      final replace = await confirm(
        context,
        title: 'Use the power from the photo?',
        message: 'The values read from the slip replace what you entered in the same boxes.',
        action: 'Use photo',
      );
      if (!replace || !mounted) return;
    }
    Motion.confirm();
    setState(() {
      _right = mergeScan(_right, s, 'right');
      _left = mergeScan(_left, s, 'left');
      if (s.ipdDistance != null) _ipd.text = s.ipdDistance! % 1 == 0 ? '${s.ipdDistance!.toInt()}' : '${s.ipdDistance}';
      _scan = s;
      _scanned = {...s.filled};
    });
  }

  Future<void> _pickRx(List<Prescription> rxs) async {
    final current = _savedRx()?.id;
    final picked = await showClaritySheet<String>(context, (ctx) {
      final c = Clarity.of(ctx);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetTitle('Which prescription?'),
              const SizedBox(height: 14),
              ClarityGroup(
                children: [
                  for (final r in rxs)
                    ClarityRow(
                      title: '${r.rxNo} · ${formatDate(r.date)}',
                      subtitle: r.hasPower
                          ? 'R ${Optics.summary(r.right)}    L ${Optics.summary(r.left)}'
                          : 'Photo only',
                      trailing: r.id == current ? Icon(Icons.check_rounded, color: c.accentText) : null,
                      onTap: () => Navigator.pop(ctx, r.id),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    });
    if (picked != null) setState(() => _rxPick = picked);
  }

  /// Saved Rx / New power / Not needed, and what goes with the choice.
  Widget _powerSection(BuildContext context) {
    final c = Clarity.of(context);
    final rxs = _savedRxs();
    final list = rxs.value ?? const <Prescription>[];
    final now = _powerNow();
    final saved = _savedRx();
    final choices = [if (list.isNotEmpty || now == _Power.saved) _Power.saved, _Power.entered, _Power.none];
    BoxDecoration card() => BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card));
    final ipdWarning = Optics.ipdWarning(double.tryParse(_ipd.text.trim()));

    final Widget body = switch (now) {
      _Power.saved when saved == null => Container(
        padding: const EdgeInsets.all(16),
        decoration: card(),
        child: list.isEmpty
            ? const SizedBox(height: 72)
            : Text(
                'The prescription this order used isn’t saved any more. Pick another, or enter the power.',
                style: inter(15, c.secondary, height: 1.4),
              ),
      ),
      _Power.saved => Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
        decoration: card(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(saved!.rxNo, style: inter(16, c.ink, weight: FontWeight.w600)),
                      const SizedBox(height: 1),
                      Text(
                        [formatDate(saved.date), if (saved.id == list.firstOrNull?.id) 'latest'].join(' · '),
                        style: inter(14, c.secondary),
                      ),
                    ],
                  ),
                ),
                if (list.length > 1) TopBarButton(label: 'Change', bold: true, onPressed: () => _pickRx(list)),
              ],
            ),
            Divider(height: 22, thickness: 1, color: c.hairline, endIndent: 8),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: saved.hasPower
                  ? PowerTable(right: saved.right, left: saved.left, compact: true)
                  : Text('Photo only. Open the prescription to see it.', style: inter(15, c.secondary)),
            ),
          ],
        ),
      ),
      _Power.entered => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            decoration: card(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ClaritySegmented<RxSource>(
                        values: RxSource.values,
                        selected: _source,
                        label: (v) => v == RxSource.inShop ? 'Tested here' : 'Doctor’s Rx',
                        onChanged: (v) => setState(() => _source = v),
                      ),
                    ),
                    if (ref.read(textScannerProvider).available) ...[
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: _scanSlip,
                        style: FilledButton.styleFrom(
                          backgroundColor: c.ink,
                          foregroundColor: c.onInk,
                          elevation: 0,
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: const StadiumBorder(),
                          textStyle: inter(14.5, c.onInk, weight: FontWeight.w600),
                        ),
                        icon: const Icon(Icons.document_scanner_outlined, size: 18),
                        label: const Text('Scan', semanticsLabel: 'Scan prescription'),
                      ),
                    ],
                  ],
                ),
                if (_scan != null && _scanned.isNotEmpty) ...[const SizedBox(height: 10), ScanNote(scan: _scan!)],
                const SizedBox(height: 12),
                PowerGridEditor(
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
                Divider(height: 8, thickness: 1, color: c.hairline),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Text('IPD', style: inter(15, c.secondary)),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 96,
                        child: TextField(
                          controller: _ipd,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,2}(\.\d?)?'))],
                          textAlign: TextAlign.center,
                          style: inter(15, c.ink, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
                          onChanged: (_) => setState(() {}),
                          decoration: miniField(context, hint: '—', suffix: 'mm'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Prescription photo',
                          textAlign: TextAlign.right,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: inter(14, c.secondary, weight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Align(
                    alignment: Alignment.centerRight,
                    // Backed up to Google Drive with the prescription, as on its own form.
                    child: PhotoStrip(paths: _photos, compact: true, onChanged: (p) => setState(() => _photos = p)),
                  ),
                ),
              ],
            ),
          ),
          if (Optics.rxWarnings(right: _right, left: _left) case final warnings when warnings.isNotEmpty) ...[
            const SizedBox(height: 10),
            ClarityNotice(text: warnings.join('\n'), icon: Icons.warning_amber_rounded),
          ],
          ClarityFootnote(ipdWarning ?? 'Optional. What’s entered here is saved as a new prescription.'),
        ],
      ),
      _Power.none => Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
        decoration: card(),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(
              icon: Icon(Icons.do_not_disturb_alt_rounded, size: 20, color: c.secondary),
              color: c.field,
              size: 36,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'No eye power on this order: a frame only, sunglasses or a repair. (Leaving “New power” empty does the same.)',
                style: inter(14.5, c.ink.withValues(alpha: 0.8), height: 1.45),
              ),
            ),
          ],
        ),
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClaritySegmented<_Power>(
          values: choices,
          selected: now,
          label: (v) => switch (v) {
            _Power.saved => 'Saved Rx',
            _Power.entered => 'New power',
            _Power.none => 'Not needed',
          },
          onChanged: (v) => setState(() => _power = v),
        ),
        const SizedBox(height: 8),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.enter,
          alignment: Alignment.topCenter,
          child: KeyedSubtree(key: ValueKey(now), child: body),
        ),
      ],
    );
  }

  Widget _bottomBar(Bill bill) {
    final cl = Clarity.of(context);
    return Container(
      decoration: BoxDecoration(
        color: cl.surface,
        border: Border(top: BorderSide(color: cl.hairline)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedNumber(
                  value: bill.total,
                  format: money,
                  style: inter(
                    21,
                    cl.ink,
                    weight: FontWeight.w600,
                    spacing: -0.4,
                  ).copyWith(fontFeatures: clarityTabular),
                ),
                AnimatedSwitcher(
                  duration: Motion.medium,
                  child: Text(
                    bill.hasDue ? '${money(bill.balance)} balance' : (bill.total > 0 ? 'Fully paid' : 'No price yet'),
                    key: ValueKey(bill.hasDue),
                    style: inter(
                      13,
                      bill.hasDue ? cl.due : cl.secondary,
                      weight: FontWeight.w600,
                    ).copyWith(fontFeatures: clarityTabular),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 168,
            child: ClarityButton(label: 'Save order', busy: _saving, onPressed: _saving ? null : _save),
          ),
        ],
      ),
    );
  }

  /// A blue "+ …" row at the foot of a card, e.g. "Add frame, lens or service".
  Widget _addRow(String label, VoidCallback? onTap, {String? disabledHint}) {
    final cl = Clarity.of(context);
    final color = onTap == null ? cl.secondary : cl.accentText;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Icon(Icons.add_rounded, size: 20, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(label, style: inter(15, color, weight: FontWeight.w600)),
            ),
            if (onTap == null && disabledHint != null) Text(disabledHint, style: inter(13, cl.secondary)),
          ],
        ),
      ),
    );
  }

  /// Items: a row per line, then "+ Add frame, lens or service".
  List<Widget> _itemsSection() {
    final cl = Clarity.of(context);
    return [
      const ClaritySectionLabel('Items', top: 20),
      ClarityGroup(
        children: [
          for (var i = 0; i < _items.length; i++)
            Dismissible(
              key: ObjectKey(_items[i]),
              direction: DismissDirection.endToStart,
              background: Container(
                color: cl.dueSoft,
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 24),
                child: Icon(Icons.delete_outline_rounded, color: cl.due),
              ),
              onDismissed: (_) {
                final removed = _items[i];
                setState(() => _items.removeAt(i));
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text('${removed.name} removed'),
                      action: SnackBarAction(label: 'Undo', onPressed: () => setState(() => _items.insert(i, removed))),
                    ),
                  );
              },
              child: ClarityRow(
                title: _items[i].name,
                titleWeight: FontWeight.w500,
                subtitle: _items[i].rate == 0
                    ? '${_items[i].category.label} · price not set'
                    : '${_items[i].category.label} · ${_items[i].qty} × ${money(_items[i].rate)}',
                trailing: Text(
                  _items[i].rate == 0 ? '—' : money(_items[i].amount),
                  style: inter(16, cl.ink, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
                ),
                onTap: () => _editItem(i),
              ),
            ),
          _addRow('Add frame, lens or service', () => _editItem()),
        ],
      ),
      if (_items.isNotEmpty) const ClarityFootnote('Tap an item to edit it, swipe left to remove.'),
    ];
  }

  /// Subtotal, discount, total; the advance and later payments; the balance.
  Widget _paymentCard(Bill bill) {
    final cl = Clarity.of(context);
    Widget pad(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: child);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(color: cl.surface, borderRadius: BorderRadius.circular(CRadius.card)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          pad(ClarityKeyValue('Subtotal', money(bill.subtotal))),
          pad(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(child: Text('Discount', style: inter(15, cl.secondary))),
                  SizedBox(
                    width: 96,
                    child: TextField(
                      controller: _discount,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                        LengthLimitingTextInputFormatter(11),
                      ],
                      textAlign: TextAlign.right,
                      style: inter(15, cl.ink, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
                      decoration: miniField(context, hint: '0'),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 84,
                    child: ClaritySegmented<DiscountType>(
                      values: DiscountType.values,
                      selected: _discountType,
                      label: (d) => d == DiscountType.flat ? '₹' : '%',
                      onChanged: (d) => setState(() => _discountType = d),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (bill.discountAmount > 0) pad(ClarityKeyValue('Less discount', '− ${money(bill.discountAmount)}')),
          pad(ClarityKeyValue('Total', money(bill.total), strong: true)),
          Divider(height: 10, thickness: 1, indent: 16, color: cl.hairline),
          for (var i = 0; i < _payments.length; i++)
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 4),
              child: ClarityKeyValue(
                '${i == 0 ? 'Advance' : 'Payment ${i + 1}'} · ${_payments[i].mode.label}',
                money(_payments[i].amount),
                color: cl.paid,
                trailing: IconButton(
                  tooltip: 'Remove payment',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _payments.removeAt(i)),
                  icon: Icon(Icons.close_rounded, size: 18, color: cl.secondary),
                ),
              ),
            ),
          _addRow(
            _payments.isEmpty ? 'Add advance' : 'Add another payment',
            bill.total <= 0 ? null : _addPayment,
            disabledHint: 'Add prices first',
          ),
          Divider(height: 4, thickness: 1, indent: 16, color: cl.hairline),
          pad(ClarityKeyValue('Balance', money(bill.balance), strong: true, color: bill.hasDue ? cl.due : cl.paid)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cl = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = _entry.linked;
    if (c != null) ref.watch(customerPrescriptionsProvider(c.id));
    final bill = _draft();
    final otherBills = c == null ? const <Bill>[] : (ref.watch(customerBillsProvider(c.id)).value ?? const <Bill>[]);
    final previousDue = otherBills.where((b) => b.id != _existing?.id && b.isDue).fold(0.0, (s, b) => s + b.balance);

    final form = <Widget>[
      CustomerEntry(controller: _entry, label: 'Customer', labelTop: 8, rows: [_amountRow(bill)]),
      if (previousDue > 0) ...[
        const SizedBox(height: 10),
        ClarityNotice(danger: true, text: '${money(previousDue)} still due on earlier bills'),
      ],
      const ClaritySectionLabel('Eye power', top: 20),
      _powerSection(context),
      ..._itemsSection(),
      const ClaritySectionLabel('Delivery', top: 20),
      ClarityGroup(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: ClaritySegmented<OrderStatus>(
              values: OrderStatus.values,
              selected: _status,
              label: (s) => s.label,
              onChanged: (s) => setState(() => _status = s),
            ),
          ),
          ClarityRow(
            leading: IconTile(
              icon: const Icon(Icons.event_available_outlined, color: Colors.white, size: 18),
              color: cl.accent,
              size: 32,
            ),
            title: _delivery == null ? 'Set delivery date' : formatDate(_delivery!),
            titleWeight: FontWeight.w500,
            subtitle: 'Promised to the customer',
            chevron: true,
            onTap: _pickDelivery,
          ),
        ],
      ),
      const ClaritySectionLabel('Payment', top: 20),
      _paymentCard(bill),
      if (_allTerms.isNotEmpty) ...[
        const ClaritySectionLabel('On the bill', top: 20),
        ClarityGroup(
          children: [
            for (final term in _allTerms)
              ClaritySwitchRow(
                title: term,
                value: _terms.contains(term),
                onChanged: (v) => setState(() => v ? _terms.add(term) : _terms.remove(term)),
              ),
          ],
        ),
      ],
      const ClaritySectionLabel('Private notes', top: 20),
      CardInputs(
        child: ClarityGroup(
          children: [
            TextField(
              controller: _notes,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              inputFormatters: [LengthLimitingTextInputFormatter(500)],
              style: inter(16, cl.ink),
              decoration: const InputDecoration(hintText: 'Optional. Never printed or shared'),
            ),
          ],
        ),
      ),
    ];

    final page = AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: cl.ground,
        // The total and Save stay in the Scaffold's bottom bar, so "Undo" messages float above them.
        bottomNavigationBar: _loading ? null : SafeArea(top: false, child: _bottomBar(bill)),
        body: SafeArea(
          child: Column(
            children: [
              // Cancel, and the title with its number and date, in one bar.
              SizedBox(
                height: 56,
                child: Row(
                  children: [
                    SizedBox(
                      width: 96,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: TopBarButton(label: 'Cancel', onPressed: () => Navigator.maybePop(context)),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              _existing == null ? 'New order' : 'Edit order ${_existing!.billNo}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: inter(16, cl.ink, weight: FontWeight.w600),
                            ),
                          ),
                          if (!_loading)
                            Text(
                              _existing == null ? formHeader(_nextNo, _date) : formatDate(_date),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: inter(12, cl.secondary).copyWith(fontFeatures: clarityTabular),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 96),
                  ],
                ),
              ),
              Expanded(
                child: CustomScrollView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    if (_loading)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.all(48),
                          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        sliver: SliverList.list(children: form),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // The customer fields come from a shared widget: give them the same look.
    return UnsavedChangesGuard(
      hasChanges: _hasChanges,
      child: ClarityInputs(child: page),
    );
  }
}

class _ItemSheet extends StatefulWidget {
  const _ItemSheet({this.initial});
  final BillItem? initial;

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _qty = TextEditingController(text: '${widget.initial?.qty ?? 1}');
  late final _rate = TextEditingController(
    text: widget.initial == null ? '' : widget.initial!.rate.toStringAsFixed(widget.initial!.rate % 1 == 0 ? 0 : 2),
  );
  late ItemCategory _category = widget.initial?.category ?? ItemCategory.frame;
  final _rateFocus = FocusNode();

  /// Set once a category is chosen by hand (or by a suggestion, or when editing).
  late bool _categoryPicked = widget.initial != null;

  static const _quick = [
    ('Frame', ItemCategory.frame, 1),
    ('Single vision lens', ItemCategory.lens, 2),
    ('Blue-cut lens', ItemCategory.lens, 2),
    ('Progressive lens', ItemCategory.lens, 2),
    ('Bifocal lens', ItemCategory.lens, 2),
    ('Contact lenses', ItemCategory.contactLens, 1),
    ('Lens solution', ItemCategory.accessory, 1),
    ('Eye test', ItemCategory.service, 1),
  ];

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    _rate.dispose();
    _rateFocus.dispose();
    super.dispose();
  }

  int get _qtyValue => (int.tryParse(_qty.text.trim()) ?? 1).clamp(1, 9999);

  void _step(int by) {
    Motion.tick();
    setState(() => _qty.text = '${(_qtyValue + by).clamp(1, 9999)}');
  }

  void _submit() {
    // Only the name: the price can be filled in once it's known.
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final rate = double.tryParse(_rate.text.trim()) ?? 0;
    Motion.tick();
    Navigator.pop(context, BillItem(name: name, category: _category, qty: _qtyValue, rate: rate));
  }

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    Widget stepButton(IconData icon, String tip, VoidCallback? onTap) => IconButton(
      tooltip: tip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: c.surface,
        fixedSize: const Size.square(36),
        minimumSize: const Size.square(36),
      ),
      icon: Icon(icon, size: 18, color: onTap == null ? c.secondary : c.ink),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(widget.initial == null ? 'Add item' : 'Edit item'),
            if (widget.initial == null) ...[
              const SizedBox(height: 16),
              Text('SUGGESTIONS', style: inter(12.5, c.secondary, weight: FontWeight.w600, spacing: 0.6)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final q in _quick)
                    Material(
                      color: _name.text == q.$1 ? c.ink : c.field,
                      shape: const StadiumBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () {
                          setState(() {
                            _name.text = q.$1;
                            _category = q.$2;
                            _categoryPicked = true;
                            _qty.text = '${q.$3}';
                          });
                          // Straight on to the price, the only thing left to type.
                          _rateFocus.requestFocus();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          child: Text(
                            q.$1,
                            style: inter(
                              14,
                              _name.text == q.$1 ? c.onInk : c.ink,
                              weight: _name.text == q.$1 ? FontWeight.w600 : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              inputFormatters: [LengthLimitingTextInputFormatter(100)],
              style: inter(17, c.ink),
              decoration: clarityField(context, label: 'Item name *').copyWith(hintText: 'e.g. Titan frame T2040'),
              // Until a category is picked by hand, it follows the name.
              onChanged: (v) => setState(() {
                if (!_categoryPicked) _category = guessCategory(v, fallback: _category);
              }),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<ItemCategory>(
              key: ValueKey(_category),
              initialValue: _category,
              decoration: clarityField(context, label: 'Category'),
              borderRadius: BorderRadius.circular(14),
              dropdownColor: c.surface,
              style: inter(17, c.ink),
              items: [for (final k in ItemCategory.values) DropdownMenuItem(value: k, child: Text(k.label))],
              onChanged: (v) => setState(() {
                _category = v ?? _category;
                _categoryPicked = true;
              }),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Container(
                  height: 58,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(14)),
                  child: Row(
                    children: [
                      stepButton(Icons.remove_rounded, 'One less', _qtyValue <= 1 ? null : () => _step(-1)),
                      SizedBox(
                        width: 48,
                        child: Semantics(
                          label: 'Quantity',
                          child: TextField(
                            controller: _qty,
                            textAlign: TextAlign.center,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(4),
                            ],
                            style: inter(17, c.ink, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              isDense: true,
                            ),
                          ),
                        ),
                      ),
                      stepButton(Icons.add_rounded, 'One more', () => _step(1)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _rate,
                    focusNode: _rateFocus,
                    autofocus: widget.initial != null,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                      LengthLimitingTextInputFormatter(11),
                    ],
                    style: inter(17, c.ink).copyWith(fontFeatures: clarityTabular),
                    decoration: clarityField(
                      context,
                      label: 'Price',
                    ).copyWith(prefixText: '₹  ', hintText: 'Can add later'),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text('No price yet? Leave it empty and add it later.', style: inter(13.5, c.secondary)),
            ),
            const SizedBox(height: 18),
            ClarityButton(
              label: widget.initial == null ? 'Add item' : 'Update item',
              onPressed: _name.text.trim().isEmpty ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}

/// The kind of item a typed name most likely is, e.g. "Blue-cut lens" is a lens.
ItemCategory guessCategory(String name, {ItemCategory fallback = ItemCategory.frame}) {
  final n = name.toLowerCase();
  bool has(List<String> words) => words.any(n.contains);
  // Accessories first: "lens solution" and "lens case" aren't lenses.
  if (has(['solution', 'case', 'cover', 'cloth', 'chain', 'cord', 'spray', 'drops'])) return ItemCategory.accessory;
  if (has(['contact'])) return ItemCategory.contactLens;
  if (has(['sunglass', 'goggle', 'shades'])) return ItemCategory.sunglasses;
  if (has(['lens', 'lenses', 'progressive', 'bifocal', 'blue-cut', 'bluecut', 'photochromic', 'anti-glare'])) {
    return ItemCategory.lens;
  }
  if (has(['test', 'repair', 'fitting', 'service', 'checkup', 'check-up', 'charge'])) return ItemCategory.service;
  if (has(['frame', 'rim', 'spectacle', 'specs'])) return ItemCategory.frame;
  return fallback;
}
