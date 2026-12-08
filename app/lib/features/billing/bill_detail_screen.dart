import 'dart:typed_data';

import 'package:flutter/services.dart' show FilteringTextInputFormatter, MissingPluginException, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../core/downloads.dart';
import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models/bill.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/contact_actions.dart';
import '../../widgets/power_grid.dart';
import '../orders/orders_screen.dart' show orderDue;
import 'bill_pdf.dart';
import 'payment_dialog.dart';

class BillDetailScreen extends ConsumerWidget {
  const BillDetailScreen({super.key, required this.billId});
  final String billId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return detailPage<Bill>(
      value: ref.watch(billProvider(billId)),
      notFound: 'Order not found',
      icon: Icons.search_off,
      builder: (bill) => _BillDetail(bill: bill),
    );
  }
}

class _BillDetail extends ConsumerWidget {
  const _BillDetail({required this.bill});
  final Bill bill;

  /// The PDF of the order as stored now (this screen's copy may be a moment
  /// old, e.g. just after delivering), and the file name to give it.
  Future<(Uint8List, String)?> _pdf(BuildContext context, WidgetRef ref) async {
    final bills = ref.read(billRepositoryProvider);
    final rxRepo = ref.read(prescriptionRepositoryProvider);
    final settings = ref.read(settingsRepositoryProvider);
    // What this screen already has live (the order, the shop, its prescription) is
    // current and needs no network; the repositories are asked only for what's missing.
    final live = ref.loaded(billProvider(bill.id));
    final shopNow = ref.loaded(settingsProvider);
    final rxId0 = (live ?? bill).prescriptionId;
    final rxNow = rxId0 == null ? null : ref.loaded(prescriptionProvider(rxId0));
    (Uint8List, String)? out;
    final ok = await runWithProgress(context, 'Preparing the PDF…', () async {
      final latest = live ?? await bills.get(bill.id) ?? bill;
      final shop = shopNow ?? await settings.get();
      final rxId = latest.prescriptionId;
      final rx = rxId == null ? null : (rxId == rxNow?.id ? rxNow : await rxRepo.get(rxId));
      final bytes = await buildBillPdf(latest, shop, rx: rx);
      out = (bytes, safeFileName([latest.isBilled ? 'Bill' : 'Order', latest.billNo, latest.customerName], 'pdf'));
    });
    return ok ? out : null;
  }

  Future<void> _sharePdf(BuildContext context, WidgetRef ref) async {
    final pdf = await _pdf(context, ref);
    if (pdf != null) await Printing.sharePdf(bytes: pdf.$1, filename: pdf.$2);
  }

  Future<void> _print(BuildContext context, WidgetRef ref) async {
    final pdf = await _pdf(context, ref);
    if (pdf != null) await Printing.layoutPdf(name: pdf.$2, onLayout: (_) async => pdf.$1);
  }

  /// Saves the PDF to Downloads/OptiBook, with "Open" on the message. Phones
  /// that can't (Android 9 and older) get the share sheet, to save it from there.
  Future<void> _download(BuildContext context, WidgetRef ref) async {
    final pdf = await _pdf(context, ref);
    if (pdf == null || !context.mounted) return;
    final (bytes, name) = pdf;
    if (!canSaveToDownloads) {
      await Printing.sharePdf(bytes: bytes, filename: name);
      return;
    }
    try {
      final saved = await saveToDownloads(name, bytes);
      if (!context.mounted) return;
      if (saved == null) {
        toast(context, 'This phone can’t save to Downloads directly. Choose “Save” or Files below.');
        await Printing.sharePdf(bytes: bytes, filename: name);
        return;
      }
      Motion.confirm();
      toast(
        context,
        'Saved in Downloads › OptiBook',
        actionLabel: 'Open',
        onAction: () async {
          if (!await openSaved(saved) && context.mounted) toast(context, 'No app on this phone opens PDFs.');
        },
      );
    } on MissingPluginException {
      // An app hot-restarted from a build made before downloading existed.
      if (context.mounted) toast(context, 'Downloading needs a fresh install of the app. Close it and run it again.');
    } on PlatformException catch (e) {
      if (context.mounted) toast(context, 'Couldn’t save the PDF. ${e.message ?? ''}'.trim());
    }
  }

  /// Saves [next]; false (after telling the user) if it couldn't even be stored on the phone.
  Future<bool> _update(BuildContext context, WidgetRef ref, Bill next) async {
    try {
      // Only what differs from the copy on screen is sent, so a payment taken on
      // another phone meanwhile is kept.
      await ref.read(billRepositoryProvider).save(next, original: bill);
      return true;
    } catch (e) {
      if (context.mounted) toast(context, 'Couldn’t save the change. ${friendlyError(e)}');
      return false;
    }
  }

  Future<void> _receive(BuildContext context, WidgetRef ref, {String title = 'Receive payment', String action = 'Add payment'}) async {
    final p = await askPayment(context, suggested: bill.balance, title: title, action: action);
    if (p == null) return;
    if (p.amount > bill.balance + 0.009) {
      if (context.mounted) toast(context, 'That is more than the balance of ${money(bill.balance)}');
      return;
    }
    if (!context.mounted || !await _update(context, ref, bill.copyWith(payments: [...bill.payments, p]))) return;
    if (!context.mounted) return;
    final left = bill.balance - p.amount;
    toast(context, left > 0.009 ? '${money(p.amount)} received. ${money(left)} still due.' : 'Paid in full');
  }

  /// Hands the order over: asks about the balance, then marks it delivered
  /// (dated today), which makes it the bill.
  Future<void> _deliver(BuildContext context, WidgetRef ref) async {
    final choice = await showModalBottomSheet<({Payment? payment})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _DeliverSheet(bill: bill),
    );
    if (choice == null || !context.mounted) return;
    final now = DateTime.now();
    final p = choice.payment;
    final next = bill.copyWith(
      status: OrderStatus.delivered,
      deliveryDate: () => DateTime(now.year, now.month, now.day),
      payments: p == null ? null : [...bill.payments, p],
    );
    if (!await _update(context, ref, next) || !context.mounted) return;
    Motion.confirm();
    toast(
      context,
      next.hasDue ? 'Delivered. ${money(next.balance)} still due.' : 'Delivered and paid. The bill is ready.',
      actionLabel: 'Share bill',
      onAction: () => _sharePdf(context, ref),
    );
  }

  Future<void> _setStatus(BuildContext context, WidgetRef ref, OrderStatus s) async {
    if (s == bill.status) return;
    if (s == OrderStatus.delivered) return _deliver(context, ref);
    Motion.tick();
    // No "let them know?" question here: while the order is Ready, a button
    // under the status track sends the message when the shop wants to.
    await _update(context, ref, bill.copyWith(status: s));
  }

  Future<void> _whatsAppReady(BuildContext context, WidgetRef ref) async {
    final shop = ref.loaded(settingsProvider) ?? await ref.read(settingsRepositoryProvider).get();
    if (!context.mounted) return;
    await openWhatsApp(
      context,
      bill.customerMobile,
      'Hello ${bill.customerName}, your order (${bill.billNo}) is ready for pick-up at ${shop.name}.'
      '${bill.hasDue ? ' Balance amount: ${money(bill.balance)}.' : ''} Thank you!',
    );
  }

  Future<void> _whatsAppDue(BuildContext context, WidgetRef ref) async {
    final shop = ref.loaded(settingsProvider) ?? await ref.read(settingsRepositoryProvider).get();
    if (!context.mounted) return;
    await openWhatsApp(
      context,
      bill.customerMobile,
      'Hello ${bill.customerName}, a gentle reminder from ${shop.name}: ${money(bill.balance)} is pending on bill ${bill.billNo}. Thank you!',
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await confirm(
      context,
      title: 'Delete order ${bill.billNo}?',
      message: 'The order and its payments move to Trash. You can restore them from Settings for 30 days.',
    );
    if (!ok) return;
    final trash = ref.read(trashRepositoryProvider);
    final bills = ref.read(billRepositoryProvider);
    if (!context.mounted || !await runWithProgress(context, 'Moving to Trash…', () => bills.delete(bill.id))) return;
    if (context.mounted) {
      toast(context, 'Moved to Trash', actionLabel: 'Undo', onAction: () => trash.restore(bill.id));
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final b = bill;
    final steps = OrderStatus.values;
    final current = steps.indexOf(b.status);
    final due = orderDue(b);
    final billed = b.isBilled;
    // The order's next step, as the main button until it's delivered.
    final (String, OrderStatus)? nextStep = switch (b.status) {
      OrderStatus.ordered => ('Send to lab', OrderStatus.inLab),
      OrderStatus.inLab => ('Mark ready', OrderStatus.ready),
      OrderStatus.ready => ('Deliver', OrderStatus.delivered),
      OrderStatus.delivered => null,
    };
    const tall = Size.fromHeight(52);

    return PageScaffold(
      title: b.billNo,
      subtitle: '${billed ? 'Bill' : 'Order'}  ·  ${formatDate(b.date)}',
      large: false,
      actions: [
        IconButton(tooltip: 'Edit', onPressed: () => context.push('/bills/${b.id}/edit'), icon: const Icon(Icons.edit_outlined)),
        PopupMenuButton<String>(
          tooltip: 'More',
          onSelected: (v) => switch (v) {
            'share' => _sharePdf(context, ref),
            'download' => _download(context, ref),
            'print' => _print(context, ref),
            'ready' => _whatsAppReady(context, ref),
            'due' => _whatsAppDue(context, ref),
            'delete' => _delete(context, ref),
            _ => null,
          },
          itemBuilder: (_) => [
            // On the bill these are buttons; an order's PDF is its order slip.
            if (!billed) ...[
              const PopupMenuItem(value: 'share', child: Text('Share order as PDF')),
              const PopupMenuItem(value: 'download', child: Text('Download order PDF')),
            ],
            const PopupMenuItem(value: 'print', child: Text('Print')),
            if (b.isDue && b.customerMobile.isNotEmpty)
              const PopupMenuItem(value: 'due', child: Text('Message: payment reminder')),
            const PopupMenuDivider(),
            PopupMenuItem(value: 'delete', child: Text('Delete order', style: TextStyle(color: t.danger))),
          ],
        ),
      ],
      bottomBar: BottomActionBar(
        child: billed
            // The bill: get it to the customer, and settle what's owed.
            ? Row(
                children: b.hasDue
                    ? [
                        IconButton.outlined(
                          tooltip: 'Download PDF',
                          constraints: const BoxConstraints.tightFor(width: 52, height: 52),
                          onPressed: () => _download(context, ref),
                          icon: const Icon(Icons.file_download_outlined),
                        ),
                        const SizedBox(width: Space.sm),
                        IconButton.outlined(
                          tooltip: 'Share bill',
                          constraints: const BoxConstraints.tightFor(width: 52, height: 52),
                          onPressed: () => _sharePdf(context, ref),
                          icon: const Icon(Icons.ios_share_rounded),
                        ),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: FilledButton(
                            onPressed: () => _receive(context, ref, title: 'Mark as paid', action: 'Mark as paid'),
                            child: const Text('Mark as paid'),
                          ),
                        ),
                      ]
                    : [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(minimumSize: tall),
                            onPressed: () => _download(context, ref),
                            icon: const Icon(Icons.file_download_outlined, size: 20),
                            label: const Text('Download'),
                          ),
                        ),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => _sharePdf(context, ref),
                            icon: const Icon(Icons.ios_share_rounded, size: 20),
                            label: const Text('Share bill'),
                          ),
                        ),
                      ],
              )
            // The order: take money any time, and move it on a step.
            : Row(
                children: [
                  if (b.hasDue) ...[
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: tall),
                        onPressed: () => _receive(context, ref),
                        child: const Text('Take payment'),
                      ),
                    ),
                    const SizedBox(width: Space.md),
                  ],
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _setStatus(context, ref, nextStep.$2),
                      icon: Icon(
                        nextStep!.$2 == OrderStatus.delivered ? Icons.handshake_outlined : Icons.arrow_forward_rounded,
                        size: 20,
                      ),
                      label: Text(nextStep.$1),
                    ),
                  ),
                ],
              ),
      ),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          sliver: SliverList.list(
            children: [
              if (b.hasTemporaryNumber)
                const AfterDelay(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: Space.md),
                    child: Note(
                      icon: Icons.cloud_off_outlined,
                      tone: 'warning',
                      text: 'Saved offline with a temporary number. The permanent order number is given automatically '
                          'when you’re back online.',
                    ),
                  ),
                ),
              FadeSlideIn(
                child: Panel(
                  padding: const EdgeInsets.all(Space.xl - 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              !b.hasDue ? 'TOTAL' : (billed ? 'BALANCE DUE' : 'TO PAY ON PICK-UP'),
                              style: context.text.labelSmall,
                            ),
                          ),
                          // Paid / Partly paid / Unpaid, as stamped on the bill.
                          Tag(
                            b.paymentLabel,
                            fg: !b.priced ? t.textSecondary : (!b.hasDue ? t.success : (billed ? t.danger : t.textSecondary)),
                            bg: !b.priced ? t.surfaceMuted : (!b.hasDue ? t.successSoft : (billed ? t.dangerSoft : t.surfaceMuted)),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.sm),
                      AnimatedNumber(
                        value: b.hasDue ? b.balance : b.total,
                        format: money,
                        style: context.text.displaySmall?.copyWith(color: b.isDue ? t.danger : t.text, fontFeatures: tabular),
                      ),
                      const SizedBox(height: Space.xs),
                      Text(
                        !b.priced
                            ? 'Add prices with ✎ Edit when they’re known'
                            : b.hasDue
                            ? 'of ${money(b.total)}  ·  ${money(b.paid)} paid'
                            : 'Fully paid${billed && b.deliveryDate != null ? '  ·  delivered ${formatDate(b.deliveryDate!)}' : ''}',
                        style: context.text.bodyMedium?.copyWith(fontFeatures: tabular),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Space.md),
              Group(
                children: [
                  GroupRow(
                    leading: Avatar(initialsOf(b.customerName)),
                    title: b.customerName,
                    subtitle: [if (b.customerMobile.isNotEmpty) b.customerMobile, formatDate(b.date)].join('  ·  '),
                    chevron: true,
                    onTap: () => context.push('/customers/${b.customerId}'),
                  ),
                ],
              ),
              SectionLabel(
                'Order status',
                trailing: due == null
                    ? null
                    : Text(
                        due.text,
                        style: context.text.labelMedium?.copyWith(
                          color: due.late ? t.danger : (due.today ? t.warning : null),
                          fontWeight: due.late || due.today ? FontWeight.w700 : null,
                        ),
                      ),
              ),
              Panel(
                padding: const EdgeInsets.fromLTRB(Space.md, Space.lg, Space.md, Space.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        for (var i = 0; i < steps.length; i++)
                          Expanded(
                            child: _Step(
                              label: steps[i].label,
                              done: i <= current,
                              active: i == current,
                              first: i == 0,
                              last: i == steps.length - 1,
                              onTap: () => _setStatus(context, ref, steps[i]),
                            ),
                          ),
                      ],
                    ),
                    // Ready: tell the customer, when the shop chooses to.
                    if (b.status == OrderStatus.ready) ...[
                      const SizedBox(height: Space.md),
                      OutlinedButton.icon(
                        onPressed: b.customerMobile.isEmpty ? null : () => _whatsAppReady(context, ref),
                        icon: const Icon(Icons.chat_bubble_outline_rounded, size: 19),
                        label: const Text('Send “ready” message'),
                      ),
                      if (b.customerMobile.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: Space.xs),
                          child: Text(
                            'No mobile number saved for ${b.customerName}.',
                            textAlign: TextAlign.center,
                            style: context.text.bodySmall,
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              if (b.prescriptionId != null) ...[
                const SectionLabel('Eye power'),
                _OrderPower(prescriptionId: b.prescriptionId!),
              ],
              const SectionLabel('Items'),
              Panel(
                padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
                child: Column(
                  children: [
                    for (final i in b.items)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(i.name, style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w500, height: 1.3)),
                                  Text('${i.qty} × ${money(i.rate)}', style: context.text.bodyMedium?.copyWith(fontFeatures: tabular)),
                                ],
                              ),
                            ),
                            Text(money(i.amount), style: context.text.titleSmall?.copyWith(fontFeatures: tabular)),
                          ],
                        ),
                      ),
                    Divider(color: t.border, height: Space.lg),
                    KeyValue('Subtotal', money(b.subtotal)),
                    if (b.discountAmount > 0)
                      KeyValue(
                        'Discount${b.discountType == DiscountType.percent ? ' (${b.discountValue.toStringAsFixed(0)}%)' : ''}',
                        '− ${money(b.discountAmount)}',
                      ),
                    KeyValue('Total', money(b.total), strong: true),
                    const SizedBox(height: Space.xs),
                  ],
                ),
              ),
              const SectionLabel('Payments'),
              Panel(
                padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
                child: Column(
                  children: [
                    if (b.payments.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Align(alignment: Alignment.centerLeft, child: Text('No payment received yet', style: context.text.bodyMedium)),
                      ),
                    for (final p in b.payments) KeyValue('${formatDate(p.date)}  ·  ${p.mode.label}', money(p.amount), padding: 8),
                    Divider(color: t.border, height: Space.lg),
                    KeyValue(
                      !b.hasDue ? 'Balance' : (billed ? 'Balance due' : 'To pay on pick-up'),
                      b.hasDue ? money(b.balance) : 'Nil',
                      strong: true,
                      color: !b.hasDue ? t.success : (billed ? t.danger : null),
                    ),
                    const SizedBox(height: Space.xs),
                  ],
                ),
              ),
              if (b.notes.isNotEmpty) ...[
                const SectionLabel('Private notes'),
                Note(text: b.notes, icon: Icons.lock_outline_rounded),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One step of the order progress track. Tapping sets the status.
class _Step extends StatelessWidget {
  const _Step({
    required this.label,
    required this.done,
    required this.active,
    required this.first,
    required this.last,
    required this.onTap,
  });
  final String label;
  final bool done;
  final bool active;
  final bool first;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final line = done ? t.accent : t.border;
    return Semantics(
      button: true,
      selected: active,
      label: 'Set status $label',
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.sm),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.xs),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: Container(height: 2, color: first ? Colors.transparent : line)),
                  AnimatedContainer(
                    duration: Motion.medium,
                    curve: Motion.enter,
                    width: active ? 22 : 14,
                    height: active ? 22 : 14,
                    decoration: BoxDecoration(
                      color: done ? t.accent : t.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: done ? t.accent : t.border, width: 2),
                    ),
                    child: active ? Icon(Icons.check_rounded, size: 14, color: t.onAccent) : null,
                  ),
                  Expanded(child: Container(height: 2, color: last ? Colors.transparent : (done && !active ? t.accent : t.border))),
                ],
              ),
              const SizedBox(height: Space.sm),
              Text(
                label,
                textAlign: TextAlign.center,
                style: context.text.labelMedium?.copyWith(
                  fontSize: 12,
                  color: active ? t.text : (done ? t.textSecondary : t.textTertiary),
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The eye power the order is made to, from its prescription. Tapping opens it.
class _OrderPower extends ConsumerWidget {
  const _OrderPower({required this.prescriptionId});
  final String prescriptionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final rx = ref.watch(prescriptionProvider(prescriptionId));
    final p = rx.value;
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: t.border),
      ),
      child: Pressable(
        onTap: p == null ? null : () => context.push('/prescriptions/$prescriptionId'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.md, Space.md, Space.md),
          child: p == null
              ? (rx.isLoading
                  ? const SkeletonBox(height: 80)
                  : Text(
                      rx.hasError ? 'Couldn’t load the prescription.' : 'Its prescription was deleted.',
                      style: context.text.bodyMedium,
                    ))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text('${p.rxNo}  ·  ${formatDate(p.date)}', style: context.text.titleSmall)),
                        Icon(Icons.chevron_right_rounded, color: t.textTertiary),
                      ],
                    ),
                    const SizedBox(height: Space.sm),
                    p.hasPower
                        ? PowerTable(right: p.right, left: p.left, compact: true)
                        : Text('Photo only. Tap to see it.', style: context.text.bodyMedium),
                    if (p.ipdDistance case final ipd?) ...[
                      const SizedBox(height: Space.sm),
                      Text(
                        'IPD ${ipd.toStringAsFixed(ipd % 1 == 0 ? 0 : 1)} mm',
                        style: context.text.bodyMedium?.copyWith(fontFeatures: tabular),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

/// Handing over the order. With money still to collect: take it now (any
/// amount, Cash / UPI / Card), or deliver and leave it due. Pops with the
/// payment taken (or none); null if closed without delivering.
class _DeliverSheet extends StatefulWidget {
  const _DeliverSheet({required this.bill});
  final Bill bill;

  @override
  State<_DeliverSheet> createState() => _DeliverSheetState();
}

class _DeliverSheetState extends State<_DeliverSheet> {
  late final _amount = TextEditingController(text: _plain(widget.bill.balance));
  var _mode = PaymentMode.cash;

  static String _plain(double v) => v <= 0 ? '' : v.toStringAsFixed(v % 1 == 0 ? 0 : 2);

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  double? get _value {
    final v = double.tryParse(_amount.text.trim());
    return v == null || v <= 0 ? null : v;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = widget.bill;
    final v = _value;
    final tooMuch = v != null && v > b.balance + 0.009;
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.page, 0, Space.page, MediaQuery.viewInsetsOf(context).bottom + Space.xl),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Deliver ${b.billNo}', style: context.text.titleLarge),
            const SizedBox(height: 2),
            Text(
              b.hasDue
                  ? '${b.customerName} has ${money(b.balance)} to pay.'
                  : '${b.customerName} has paid in full. Delivering makes this the bill.',
              style: context.text.bodyMedium?.copyWith(fontFeatures: tabular),
            ),
            if (b.hasDue) ...[
              const SizedBox(height: Space.lg),
              TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
                style: context.text.headlineSmall?.copyWith(fontFeatures: tabular),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Collected now',
                  prefixText: '₹  ',
                  errorText: tooMuch ? 'More than the ${money(b.balance)} to pay' : null,
                ),
              ),
              const SizedBox(height: Space.lg),
              const FieldLabel('Paid by'),
              Segmented<PaymentMode>(
                values: PaymentMode.values,
                selected: _mode,
                label: (m) => m.label,
                onChanged: (m) => setState(() => _mode = m),
              ),
              const SizedBox(height: Space.xl),
              FilledButton(
                onPressed: v == null || tooMuch
                    ? null
                    : () => Navigator.pop(context, (payment: Payment(amount: v, mode: _mode, date: DateTime.now()))),
                child: Text(v == null || tooMuch
                    ? 'Collect and deliver'
                    : (v >= b.balance - 0.009 ? 'Collect ${money(v)} and deliver' : 'Collect ${money(v)}, rest due')),
              ),
              const SizedBox(height: Space.sm),
              TextButton(
                onPressed: () => Navigator.pop(context, (payment: null)),
                child: Text('Deliver, ${money(b.balance)} to be paid later', style: TextStyle(color: t.danger)),
              ),
            ] else ...[
              const SizedBox(height: Space.xl),
              FilledButton(
                onPressed: () => Navigator.pop(context, (payment: null)),
                child: const Text('Deliver'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
