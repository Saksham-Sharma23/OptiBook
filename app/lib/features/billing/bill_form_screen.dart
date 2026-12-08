import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/optics.dart';
import '../../core/theme.dart';
import '../../data/models/bill.dart';
import '../../data/models/customer.dart';
import '../../data/models/prescription.dart';
import '../../data/photos/photo_sync.dart';
import '../../data/providers.dart';
import '../../data/scan/rx_parser.dart';
import '../../data/scan/text_scanner.dart';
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

/// New order (optionally for a customer / prescription) or edit [billId]. An
/// order is stored as a bill: the same record is printed or shared as the bill.
class BillFormScreen extends ConsumerStatefulWidget {
  const BillFormScreen({super.key, this.billId, this.customerId, this.prescriptionId});
  final String? billId;
  final String? customerId;
  final String? prescriptionId;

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
        _items.addAll(b.items);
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
      _terms.addAll(_allTerms);
      if (widget.customerId != null) {
        final c = ref.loaded(customerProvider(widget.customerId!)) ?? await customers.get(widget.customerId!);
        if (!mounted) return;
        if (c != null) _entry.link(c);
      }
      _rxPick = widget.prescriptionId;
      unawaited(bills.previewNextNumber().then((n) {
        if (mounted && n != null) setState(() => _nextNo = n);
      }));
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

  void _customerChanged() {
    final id = _entry.linked?.id;
    if (id != _linkedId) {
      _linkedId = id;
      _rxPick = null; // a prescription belongs to one customer
    }
    if (mounted) setState(() {});
  }
  bool _hasChanges() => _initial != null && _signature() != _initial;

  @override
  void dispose() {
    _entry.dispose();
    _discount.dispose();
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
      items: List.of(_items),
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
    final item = await showModalBottomSheet<BillItem>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ItemSheet(initial: index == null ? null : _items[index]),
    );
    if (item == null) return;
    setState(() => index == null ? _items.add(item) : _items[index] = item);
  }

  Future<void> _addPayment() async {
    if (_payments.length >= kMaxBillPayments) {
      toast(context, 'An order can have up to $kMaxBillPayments payments');
      return;
    }
    final p = await askPayment(context, suggested: _draft().balance, title: _payments.isEmpty ? 'Advance received' : 'Add payment');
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
        final rx = await rxRepo.save(Prescription(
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
        ));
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
      toast(context, _existing != null ? 'Changes saved' : (saved.hasTemporaryNumber ? 'Order saved' : 'Order ${saved.billNo} saved'));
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
    final t = context.tokens;
    final current = _savedRx()?.id;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final r in rxs)
                GroupRow(
                  title: '${r.rxNo}  ·  ${formatDate(r.date)}',
                  subtitle: r.hasPower ? 'R ${Optics.summary(r.right)}    L ${Optics.summary(r.left)}' : 'Photo only',
                  trailing: r.id == current ? Icon(Icons.check_rounded, color: t.accent) : null,
                  onTap: () => Navigator.pop(ctx, r.id),
                ),
              const SizedBox(height: Space.md),
            ],
          ),
        ),
      ),
    );
    if (picked != null) setState(() => _rxPick = picked);
  }

  /// Saved Rx / New power / Not needed, and what goes with the choice.
  Widget _powerSection(BuildContext context) {
    final t = context.tokens;
    final rxs = _savedRxs();
    final list = rxs.value ?? const <Prescription>[];
    final now = _powerNow();
    final saved = _savedRx();
    final choices = [if (list.isNotEmpty || now == _Power.saved) _Power.saved, _Power.entered, _Power.none];

    final Widget body = switch (now) {
      _Power.saved when saved == null => Panel(
        child: list.isEmpty
            ? const SkeletonBox(height: 72)
            : Text(
                'The prescription this order used isn’t saved any more. Pick another, or enter the power.',
                style: context.text.bodyMedium,
              ),
      ),
      _Power.saved => Panel(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.sm, Space.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(saved!.rxNo, style: context.text.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        [formatDate(saved.date), if (saved.id == list.firstOrNull?.id) 'latest'].join('  ·  '),
                        style: context.text.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (list.length > 1) TextButton(onPressed: () => _pickRx(list), child: const Text('Change')),
              ],
            ),
            const SizedBox(height: Space.sm),
            Padding(
              padding: const EdgeInsets.only(right: Space.sm),
              child: saved.hasPower
                  ? PowerTable(right: saved.right, left: saved.left, compact: true)
                  : Text('Photo only. Open the prescription to see it.', style: context.text.bodyMedium),
            ),
          ],
        ),
      ),
      _Power.entered => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Segmented<RxSource>(
            values: RxSource.values,
            selected: _source,
            label: (v) => v == RxSource.inShop ? 'Tested here' : 'Doctor’s Rx',
            onChanged: (v) => setState(() => _source = v),
          ),
          const SizedBox(height: Space.md),
          if (ref.read(textScannerProvider).available) ...[
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: _scanSlip,
              icon: const Icon(Icons.document_scanner_outlined, size: 20),
              label: const Text('Scan prescription'),
            ),
            const SizedBox(height: Space.md),
          ],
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
          if (Optics.rxWarnings(right: _right, left: _left) case final warnings when warnings.isNotEmpty) ...[
            const SizedBox(height: Space.sm),
            Note(icon: Icons.warning_amber_rounded, tone: 'warning', text: warnings.join('\n')),
          ],
          const SizedBox(height: Space.md),
          TextField(
            controller: _ipd,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,2}(\.\d?)?'))],
            style: const TextStyle(fontFeatures: tabular),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'IPD distance',
              suffixText: 'mm',
              helperText: Optics.ipdWarning(double.tryParse(_ipd.text.trim())) ??
                  'Optional. What’s entered here is saved as a new prescription.',
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: Space.lg),
          const FieldLabel('Prescription photo'),
          // Backed up to Google Drive with the prescription, as on its own form.
          PhotoStrip(paths: _photos, onChanged: (p) => setState(() => _photos = p)),
        ],
      ),
      _Power.none => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xs),
        child: Text(
          'No eye power on this order: a frame only, sunglasses or a repair. (Leaving “New power” empty does the same.)',
          style: context.text.bodyMedium?.copyWith(color: t.textSecondary),
        ),
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Segmented<_Power>(
          values: choices,
          selected: now,
          label: (v) => switch (v) {
            _Power.saved => 'Saved Rx',
            _Power.entered => 'New power',
            _Power.none => 'Not needed',
          },
          onChanged: (v) => setState(() => _power = v),
        ),
        const SizedBox(height: Space.md),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.enter,
          alignment: Alignment.topCenter,
          child: KeyedSubtree(key: ValueKey(now), child: body),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = _entry.linked;
    if (c != null) ref.watch(customerPrescriptionsProvider(c.id));
    final bill = _draft();
    final otherBills = c == null ? const <Bill>[] : (ref.watch(customerBillsProvider(c.id)).value ?? const <Bill>[]);
    final previousDue = otherBills.where((b) => b.id != _existing?.id && b.isDue).fold(0.0, (s, b) => s + b.balance);

    final page = PageScaffold(
      title: _existing == null ? 'New order' : 'Edit order ${_existing!.billNo}',
      subtitle: _loading ? null : (_existing == null ? formHeader(_nextNo, _date) : formatDate(_date)),
      large: false,
      bottomBar: _loading
          ? null
          : BottomActionBar(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedNumber(value: bill.total, format: money, style: context.text.titleLarge?.copyWith(fontFeatures: tabular)),
                        AnimatedSwitcher(
                          duration: Motion.medium,
                          child: Text(
                            bill.hasDue ? '${money(bill.balance)} balance' : (bill.total > 0 ? 'Fully paid' : 'No price yet'),
                            key: ValueKey(bill.hasDue),
                            style: context.text.labelMedium?.copyWith(
                              color: bill.hasDue ? t.danger : t.textSecondary,
                              fontFeatures: tabular,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Save order'),
                    ),
                  ),
                ],
              ),
            ),
      slivers: [
        if (_loading)
          const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator(strokeWidth: 2))))
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            sliver: SliverList.list(
              children: [
                const SectionLabel('Customer', top: 0),
                CustomerEntry(controller: _entry),
                if (previousDue > 0) ...[
                  const SizedBox(height: Space.sm),
                  Note(text: '${money(previousDue)} still due on earlier bills', icon: Icons.info_outline_rounded, tone: 'danger'),
                ],
                const SectionLabel('Eye power'),
                _powerSection(context),
                SectionLabel(
                  'Items',
                  trailing: _items.isEmpty ? null : TextButton(onPressed: () => _editItem(), child: const Text('Add item')),
                ),
                _items.isEmpty
                    ? Container(
                        decoration: BoxDecoration(
                          color: t.surface,
                          borderRadius: BorderRadius.circular(Radii.lg),
                          border: Border.all(color: t.border),
                        ),
                        child: Pressable(
                          onTap: () => _editItem(),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: Space.xl),
                            child: Column(
                              children: [
                                Icon(Icons.add_circle_outline_rounded, color: t.accent),
                                const SizedBox(height: Space.sm),
                                Text('Add frame, lens or service', style: context.text.labelLarge?.copyWith(color: t.accent)),
                              ],
                            ),
                          ),
                        ),
                      )
                    : Group(
                        children: [
                          for (var i = 0; i < _items.length; i++)
                            Dismissible(
                              key: ObjectKey(_items[i]),
                              direction: DismissDirection.endToStart,
                              background: Container(
                                color: t.dangerSoft,
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: Space.xl),
                                child: Icon(Icons.delete_outline_rounded, color: t.danger),
                              ),
                              onDismissed: (_) {
                                final removed = _items[i];
                                setState(() => _items.removeAt(i));
                                ScaffoldMessenger.of(context)
                                  ..hideCurrentSnackBar()
                                  ..showSnackBar(SnackBar(
                                    content: Text('${removed.name} removed'),
                                    action: SnackBarAction(label: 'Undo', onPressed: () => setState(() => _items.insert(i, removed))),
                                  ));
                              },
                              child: GroupRow(
                                title: _items[i].name,
                                subtitle: _items[i].rate == 0
                                    ? '${_items[i].category.label}  ·  price not set'
                                    : '${_items[i].category.label}  ·  ${_items[i].qty} × ${money(_items[i].rate)}',
                                trailing: Text(_items[i].rate == 0 ? '—' : money(_items[i].amount),
                                    style: context.text.titleSmall?.copyWith(fontFeatures: tabular)),
                                onTap: () => _editItem(i),
                              ),
                            ),
                        ],
                      ),
                if (_items.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.sm, left: Space.xs),
                    child: Text('Tap to edit, swipe left to remove', style: context.text.bodySmall),
                  ),
                const SectionLabel('Delivery'),
                FilterBarInline(
                  values: OrderStatus.values,
                  selected: _status,
                  label: (s) => s.label,
                  onSelected: (s) => setState(() => _status = s),
                ),
                const SizedBox(height: Space.md),
                Group(
                  children: [
                    GroupRow(
                      leading: Icon(Icons.event_available_outlined, color: t.textSecondary),
                      title: _delivery == null ? 'Set delivery date' : formatDate(_delivery!),
                      subtitle: 'Promised to the customer',
                      chevron: true,
                      onTap: _pickDelivery,
                    ),
                  ],
                ),
                const SectionLabel('Payment'),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      KeyValue('Subtotal', money(bill.subtotal)),
                      const SizedBox(height: Space.sm),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _discount,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                                LengthLimitingTextInputFormatter(11),
                              ],
                              style: const TextStyle(fontFeatures: tabular),
                              decoration: InputDecoration(
                                labelText: 'Discount',
                                prefixText: _discountType == DiscountType.flat ? '₹  ' : null,
                                suffixText: _discountType == DiscountType.percent ? '%' : null,
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          const SizedBox(width: Space.md),
                          SizedBox(
                            width: 110,
                            child: Segmented<DiscountType>(
                              values: DiscountType.values,
                              selected: _discountType,
                              label: (d) => d == DiscountType.flat ? '₹' : '%',
                              onChanged: (d) => setState(() => _discountType = d),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.sm),
                      if (bill.discountAmount > 0) KeyValue('Discount', '− ${money(bill.discountAmount)}'),
                      KeyValue('Total', money(bill.total), strong: true),
                      const SizedBox(height: Space.sm),
                      Divider(color: t.border),
                      const SizedBox(height: Space.sm),
                      for (var i = 0; i < _payments.length; i++)
                        Row(
                          children: [
                            Expanded(
                              child: KeyValue(
                                '${i == 0 ? 'Advance' : 'Payment ${i + 1}'}  ·  ${_payments[i].mode.label}',
                                money(_payments[i].amount),
                                color: t.success,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Remove payment',
                              onPressed: () => setState(() => _payments.removeAt(i)),
                              icon: Icon(Icons.close_rounded, size: 18, color: t.textTertiary),
                            ),
                          ],
                        ),
                      OutlinedButton.icon(
                        onPressed: bill.total <= 0 ? null : _addPayment,
                        icon: const Icon(Icons.add_rounded, size: 20),
                        label: Text(_payments.isEmpty ? 'Add advance' : 'Add another payment'),
                      ),
                      const SizedBox(height: Space.sm),
                      KeyValue('Balance', money(bill.balance), strong: true, color: bill.hasDue ? t.danger : t.success),
                    ],
                  ),
                ),
                if (_allTerms.isNotEmpty) ...[
                  const SectionLabel('Printed on bill'),
                  Group(
                    children: [
                      for (final term in _allTerms)
                        // Its own Material, so the tap ripple shows over the Group's background.
                        Material(
                          type: MaterialType.transparency,
                          child: CheckboxListTile(
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: const EdgeInsets.symmetric(horizontal: Space.sm),
                            value: _terms.contains(term),
                            title: Text(term, style: context.text.bodyMedium?.copyWith(color: t.text)),
                            onChanged: (v) => setState(() => v == true ? _terms.add(term) : _terms.remove(term)),
                          ),
                        ),
                    ],
                  ),
                ],
                const SectionLabel('Private notes'),
                TextField(
                  controller: _notes,
                  maxLines: 2,
                  maxLength: 500,
                  decoration: const InputDecoration(hintText: 'Optional. Not printed or shared'),
                ),
              ],
            ),
          ),
      ],
    );
    return UnsavedChangesGuard(hasChanges: _hasChanges, child: page);
  }
}

/// Wrapping chip group used inside forms (no horizontal scroll).
class FilterBarInline<T> extends StatelessWidget {
  const FilterBarInline({super.key, required this.values, required this.selected, required this.label, required this.onSelected});
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Wrap(
      spacing: Space.sm,
      runSpacing: Space.sm,
      children: [
        for (final v in values)
          GestureDetector(
            onTap: () {
              if (v != selected) Motion.tick();
              onSelected(v);
            },
            child: AnimatedContainer(
              duration: Motion.medium,
              curve: Motion.enter,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              decoration: BoxDecoration(
                color: v == selected ? t.text : t.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: v == selected ? t.text : t.border),
              ),
              child: Text(
                label(v),
                style: context.text.labelMedium?.copyWith(color: v == selected ? t.bg : t.textSecondary, fontWeight: FontWeight.w600),
              ),
            ),
          ),
      ],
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
      text: widget.initial == null ? '' : widget.initial!.rate.toStringAsFixed(widget.initial!.rate % 1 == 0 ? 0 : 2));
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

  void _submit() {
    // Only the name: the price can be filled in once it's known.
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final rate = double.tryParse(_rate.text.trim()) ?? 0;
    final qty = (int.tryParse(_qty.text.trim()) ?? 1).clamp(1, 9999);
    Motion.tick();
    Navigator.pop(context, BillItem(name: name, category: _category, qty: qty, rate: rate));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.page, 0, Space.page, MediaQuery.viewInsetsOf(context).bottom + Space.xl),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.initial == null ? 'Add item' : 'Edit item', style: context.text.titleLarge),
            if (widget.initial == null) ...[
              const SizedBox(height: Space.lg),
              Text('SUGGESTIONS', style: context.text.labelSmall),
              const SizedBox(height: Space.sm),
              Wrap(
                spacing: Space.sm,
                runSpacing: Space.sm,
                children: [
                  for (final q in _quick)
                    Material(
                      color: _name.text == q.$1 ? t.accentSoft : t.surfaceMuted,
                      borderRadius: BorderRadius.circular(Radii.sm),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(Radii.sm),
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
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          child: Text(q.$1,
                              style: context.text.labelMedium?.copyWith(color: _name.text == q.$1 ? t.accent : t.text)),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: Space.lg),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              inputFormatters: [LengthLimitingTextInputFormatter(100)],
              decoration: const InputDecoration(labelText: 'Item name *', hintText: 'e.g. Titan frame T2040'),
              // Until a category is picked by hand, it follows the name.
              onChanged: (v) => setState(() {
                if (!_categoryPicked) _category = guessCategory(v, fallback: _category);
              }),
            ),
            const SizedBox(height: Space.md),
            DropdownButtonFormField<ItemCategory>(
              key: ValueKey(_category),
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'Category'),
              borderRadius: BorderRadius.circular(Radii.md),
              items: [for (final c in ItemCategory.values) DropdownMenuItem(value: c, child: Text(c.label))],
              onChanged: (v) => setState(() {
                _category = v ?? _category;
                _categoryPicked = true;
              }),
            ),
            const SizedBox(height: Space.md),
            Row(
              children: [
                SizedBox(
                  width: 96,
                  child: TextField(
                    controller: _qty,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                    style: const TextStyle(fontFeatures: tabular),
                    decoration: const InputDecoration(labelText: 'Qty'),
                  ),
                ),
                const SizedBox(width: Space.md),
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
                    style: const TextStyle(fontFeatures: tabular),
                    decoration: const InputDecoration(labelText: 'Price', prefixText: '₹  ', hintText: 'Can add later'),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.xl),
            FilledButton(
              onPressed: _name.text.trim().isEmpty ? null : _submit,
              child: Text(widget.initial == null ? 'Add item' : 'Update item'),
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
