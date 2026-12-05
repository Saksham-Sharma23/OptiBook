import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models/bill.dart';
import '../../data/models/prescription.dart';
import '../../data/models/shop.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/contact_actions.dart';
import 'bill_pdf.dart';
import 'payment_dialog.dart';

class BillDetailScreen extends ConsumerWidget {
  const BillDetailScreen({super.key, required this.billId});
  final String billId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return detailPage<Bill>(
      value: ref.watch(billProvider(billId)),
      notFound: 'Bill not found',
      icon: Icons.search_off,
      builder: (bill) => _BillDetail(bill: bill),
    );
  }
}

class _BillDetail extends ConsumerWidget {
  const _BillDetail({required this.bill});
  final Bill bill;

  Future<(ShopSettings, Prescription?)> _pdfInputs(WidgetRef ref) async {
    final rxRepo = ref.read(prescriptionRepositoryProvider);
    final shop = await ref.read(settingsRepositoryProvider).get();
    final rx = bill.prescriptionId == null ? null : await rxRepo.get(bill.prescriptionId!);
    return (shop, rx);
  }

  Future<void> _sharePdf(BuildContext context, WidgetRef ref) async {
    Uint8List? bytes;
    final ok = await runWithProgress(context, 'Preparing the PDF…', () async {
      final (shop, rx) = await _pdfInputs(ref);
      bytes = await buildBillPdf(bill, shop, rx: rx);
    });
    if (ok && bytes != null) await Printing.sharePdf(bytes: bytes!, filename: '${bill.billNo}.pdf');
  }

  Future<void> _print(BuildContext context, WidgetRef ref) async {
    Uint8List? bytes;
    final ok = await runWithProgress(context, 'Preparing the PDF…', () async {
      final (shop, rx) = await _pdfInputs(ref);
      bytes = await buildBillPdf(bill, shop, rx: rx);
    });
    if (ok && bytes != null) await Printing.layoutPdf(name: bill.billNo, onLayout: (_) async => bytes!);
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

  Future<void> _receive(BuildContext context, WidgetRef ref) async {
    final p = await askPayment(context, suggested: bill.balance);
    if (p == null) return;
    if (p.amount > bill.balance + 0.009) {
      if (context.mounted) toast(context, 'That is more than the balance of ${money(bill.balance)}');
      return;
    }
    if (!context.mounted || !await _update(context, ref, bill.copyWith(payments: [...bill.payments, p]))) return;
    if (context.mounted) toast(context, '${money(p.amount)} received');
  }

  Future<void> _setStatus(BuildContext context, WidgetRef ref, OrderStatus s) async {
    if (s == bill.status) return;
    Motion.tick();
    if (!await _update(context, ref, bill.copyWith(status: s))) return;
    if (!context.mounted || s != OrderStatus.ready || bill.customerMobile.isEmpty) return;
    final notify = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Let them know?'),
        content: Text('Send ${bill.customerName} a WhatsApp message that the order is ready for pick-up.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Send message')),
        ],
      ),
    );
    if (notify == true && context.mounted) await _whatsAppReady(context, ref);
  }

  Future<void> _whatsAppReady(BuildContext context, WidgetRef ref) async {
    final shop = await ref.read(settingsRepositoryProvider).get();
    if (!context.mounted) return;
    await openWhatsApp(
      context,
      bill.customerMobile,
      'Hello ${bill.customerName}, your order (${bill.billNo}) is ready for pick-up at ${shop.name}.'
      '${bill.hasDue ? ' Balance amount: ${money(bill.balance)}.' : ''} Thank you!',
    );
  }

  Future<void> _whatsAppDue(BuildContext context, WidgetRef ref) async {
    final shop = await ref.read(settingsRepositoryProvider).get();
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
      title: 'Delete ${bill.billNo}?',
      message: 'The bill and its payments move to Trash. You can restore them from Settings for 30 days.',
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

    return PageScaffold(
      title: b.billNo,
      large: false,
      actions: [
        IconButton(tooltip: 'Edit', onPressed: () => context.push('/bills/${b.id}/edit'), icon: const Icon(Icons.edit_outlined)),
        PopupMenuButton<String>(
          tooltip: 'More',
          onSelected: (v) => switch (v) {
            'print' => _print(context, ref),
            'ready' => _whatsAppReady(context, ref),
            'due' => _whatsAppDue(context, ref),
            'delete' => _delete(context, ref),
            _ => null,
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'print', child: Text('Print')),
            if (b.customerMobile.isNotEmpty) const PopupMenuItem(value: 'ready', child: Text('Message: order ready')),
            if (b.hasDue && b.customerMobile.isNotEmpty)
              const PopupMenuItem(value: 'due', child: Text('Message: payment reminder')),
            const PopupMenuDivider(),
            PopupMenuItem(value: 'delete', child: Text('Delete bill', style: TextStyle(color: t.danger))),
          ],
        ),
      ],
      bottomBar: BottomActionBar(
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () => _sharePdf(context, ref),
                icon: const Icon(Icons.ios_share_rounded, size: 20),
                label: const Text('Share PDF'),
              ),
            ),
            if (b.hasDue) ...[
              const SizedBox(width: Space.md),
              Expanded(
                child: FilledButton(onPressed: () => _receive(context, ref), child: const Text('Receive payment')),
              ),
            ],
          ],
        ),
      ),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          sliver: SliverList.list(
            children: [
              if (b.hasTemporaryNumber) ...[
                const Note(
                  icon: Icons.cloud_off_outlined,
                  tone: 'warning',
                  text: 'Saved offline with a temporary number. The permanent bill number is given automatically '
                      'when you’re back online.',
                ),
                const SizedBox(height: Space.md),
              ],
              FadeSlideIn(
                child: Panel(
                  padding: const EdgeInsets.all(Space.xl - 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(b.hasDue ? 'BALANCE DUE' : 'TOTAL', style: context.text.labelSmall),
                      const SizedBox(height: Space.sm),
                      AnimatedNumber(
                        value: b.hasDue ? b.balance : b.total,
                        format: money,
                        style: context.text.displaySmall?.copyWith(color: b.hasDue ? t.danger : t.text, fontFeatures: tabular),
                      ),
                      const SizedBox(height: Space.xs),
                      Text(
                        b.hasDue ? 'of ${money(b.total)}  ·  ${money(b.paid)} paid' : 'Fully paid  ·  ${formatDate(b.date)}',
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
                  if (b.prescriptionId != null)
                    GroupRow(
                      leading: Icon(Icons.remove_red_eye_outlined, color: t.textSecondary),
                      title: 'Linked prescription',
                      chevron: true,
                      onTap: () => context.push('/prescriptions/${b.prescriptionId}'),
                    ),
                ],
              ),
              SectionLabel(
                'Order status',
                trailing: b.deliveryDate == null
                    ? null
                    : Text('Pick-up ${formatShortDate(b.deliveryDate!)}', style: context.text.labelMedium),
              ),
              Panel(
                padding: const EdgeInsets.fromLTRB(Space.md, Space.lg, Space.md, Space.md),
                child: Row(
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
              ),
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
                    KeyValue(b.hasDue ? 'Balance due' : 'Balance', b.hasDue ? money(b.balance) : 'Nil',
                        strong: true, color: b.hasDue ? t.danger : t.success),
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
