import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models/bill.dart';
import '../../data/models/prescription.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/customer_entry.dart';
import 'payment_dialog.dart';

/// New bill (optionally for a customer / prescription) or edit [billId].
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

  /// The bill number a new bill will most likely get, shown in the header.
  String? _nextNo;
  String? _rxId;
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // Read repositories before any await: the screen may close mid-load.
    final bills = ref.read(billRepositoryProvider);
    final customers = ref.read(customerRepositoryProvider);
    final settings = await ref.read(settingsRepositoryProvider).get();
    if (!mounted) return;
    _allTerms = [...settings.terms];
    if (widget.billId != null) {
      final b = await bills.get(widget.billId!);
      if (b != null) {
        _existing = b;
        final c = await customers.get(b.customerId);
        if (c != null) _entry.link(c);
        _rxId = b.prescriptionId;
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
        final c = await customers.get(widget.customerId!);
        if (c != null) _entry.link(c);
      }
      _rxId = widget.prescriptionId;
      _nextNo = await bills.previewNextNumber();
    }
    if (!mounted) return;
    _linkedId = _entry.linked?.id;
    _entry.addListener(_customerChanged);
    setState(() => _loading = false);
    _initial = _signature();
  }

  /// The form's contents when it opened, to tell whether anything changed since.
  String? _initial;
  String _signature() => jsonEncode({..._draft().toMap(), 'customer': _entry.signature});

  void _customerChanged() {
    final id = _entry.linked?.id;
    if (id != _linkedId) {
      _linkedId = id;
      _rxId = null; // a prescription belongs to one customer
    }
    if (mounted) setState(() {});
  }
  bool _hasChanges() => _initial != null && _signature() != _initial;

  @override
  void dispose() {
    _entry.dispose();
    _discount.dispose();
    _notes.dispose();
    super.dispose();
  }

  Bill _draft() {
    final c = _entry.current;
    return (_existing ??
            Bill(id: '', billNo: '', customerId: c.id, customerName: c.name, customerMobile: c.mobile, date: _date))
        .copyWith(
      customerId: c.id,
      customerName: c.name,
      customerMobile: c.mobile,
      prescriptionId: () => _rxId,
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
      toast(context, 'A bill can have up to $kMaxBillItems items');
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
      toast(context, 'A bill can have up to $kMaxBillPayments payments');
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
    if (_items.isEmpty) {
      toast(context, 'Add at least one item');
      return;
    }
    final draft = _draft();
    if (draft.total > kMaxBillTotal) {
      toast(context, 'The bill total is too large. Check the prices and quantities.');
      return;
    }
    if (draft.balance < -0.009) {
      toast(context, 'Payments are more than the bill total. Remove or reduce a payment.');
      return;
    }
    final customers = ref.read(customerRepositoryProvider);
    if (!await confirmNewCustomer(context, _entry, customers) || !mounted) return;
    setState(() => _saving = true);
    try {
      // A customer typed on this form is created now, then the bill is made out to them.
      await _entry.saveIfNew(customers);
      // An edit sends only what changed since the form opened (see BillPatch).
      final saved = await ref.read(billRepositoryProvider).save(_draft(), original: _existing);
      if (!mounted) return;
      Motion.confirm();
      toast(context, _existing == null ? '${saved.billNo} saved' : 'Changes saved');
      if (_existing == null) {
        context.pushReplacement('/bills/${saved.id}');
      } else {
        context.pop();
      }
    } catch (e) {
      if (mounted) toast(context, 'Couldn’t save the bill. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bill = _draft();
    final c = _entry.linked;
    final otherBills = c == null ? const <Bill>[] : (ref.watch(customerBillsProvider(c.id)).value ?? const <Bill>[]);
    final previousDue = otherBills.where((b) => b.id != _existing?.id && b.hasDue).fold(0.0, (s, b) => s + b.balance);
    final rxs = c == null ? const <Prescription>[] : (ref.watch(customerPrescriptionsProvider(c.id)).value ?? const <Prescription>[]);
    final linked = rxs.where((r) => r.id == _rxId).firstOrNull;

    final page = PageScaffold(
      title: _existing == null ? 'New bill' : 'Edit ${_existing!.billNo}',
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
                            bill.hasDue ? '${money(bill.balance)} balance' : (bill.total > 0 ? 'Fully paid' : 'Add items'),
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
                          : const Text('Save bill'),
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
                CustomerEntry(
                  controller: _entry,
                  footer: [
                    if (rxs.isNotEmpty)
                      GroupRow(
                        leading: Icon(Icons.remove_red_eye_outlined, color: t.textSecondary),
                        title: linked == null ? 'Link a prescription' : 'Prescription ${linked.rxNo}',
                        subtitle: linked == null ? 'Optional, printed on the bill' : formatDate(linked.date),
                        chevron: true,
                        onTap: () async {
                          final picked = await showModalBottomSheet<String>(
                            context: context,
                            builder: (ctx) => SafeArea(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  GroupRow(title: 'No prescription', onTap: () => Navigator.pop(ctx, '')),
                                  for (final r in rxs)
                                    GroupRow(
                                      title: r.rxNo,
                                      subtitle: formatDate(r.date),
                                      trailing: r.id == _rxId ? Icon(Icons.check_rounded, color: t.accent) : null,
                                      onTap: () => Navigator.pop(ctx, r.id),
                                    ),
                                  const SizedBox(height: Space.md),
                                ],
                              ),
                            ),
                          );
                          if (picked != null) setState(() => _rxId = picked.isEmpty ? null : picked);
                        },
                      ),
                  ],
                ),
                if (previousDue > 0) ...[
                  const SizedBox(height: Space.sm),
                  Note(text: '${money(previousDue)} still due on earlier bills', icon: Icons.info_outline_rounded, tone: 'danger'),
                ],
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
                                subtitle: '${_items[i].category.label}  ·  ${_items[i].qty} × ${money(_items[i].rate)}',
                                trailing: Text(money(_items[i].amount), style: context.text.titleSmall?.copyWith(fontFeatures: tabular)),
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
                const SectionLabel('Order'),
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
                      title: _delivery == null ? 'Set pick-up date' : formatDate(_delivery!),
                      subtitle: 'Pick-up date',
                      chevron: true,
                      onTap: _pickDelivery,
                    ),
                  ],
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
                  decoration: const InputDecoration(hintText: 'Not printed or shared'),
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
    super.dispose();
  }

  void _submit() {
    final rate = double.tryParse(_rate.text.trim());
    final qty = int.tryParse(_qty.text.trim()) ?? 1;
    if (_name.text.trim().isEmpty || rate == null || qty < 1) return;
    Motion.tick();
    Navigator.pop(context, BillItem(name: _name.text.trim(), category: _category, qty: qty, rate: rate));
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
                        onTap: () => setState(() {
                          _name.text = q.$1;
                          _category = q.$2;
                          _qty.text = '${q.$3}';
                        }),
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
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: Space.md),
            DropdownButtonFormField<ItemCategory>(
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'Category'),
              borderRadius: BorderRadius.circular(Radii.md),
              items: [for (final c in ItemCategory.values) DropdownMenuItem(value: c, child: Text(c.label))],
              onChanged: (v) => setState(() => _category = v ?? _category),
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
                    autofocus: widget.initial != null,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                      LengthLimitingTextInputFormatter(11),
                    ],
                    style: const TextStyle(fontFeatures: tabular),
                    decoration: const InputDecoration(labelText: 'Price per unit *', prefixText: '₹  '),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.xl),
            FilledButton(onPressed: _submit, child: Text(widget.initial == null ? 'Add item' : 'Update item')),
          ],
        ),
      ),
    );
  }
}
