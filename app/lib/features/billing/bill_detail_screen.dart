import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart' show MissingPluginException, PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../../core/clarity.dart';
import '../../core/downloads.dart';
import '../../core/format.dart';
import '../../core/motion.dart';
import '../../data/models/bill.dart';
import '../../data/providers.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart';
import '../../widgets/contact_actions.dart';
import '../../widgets/power_grid.dart';
import '../orders/lens_order.dart';
import '../orders/orders_screen.dart' show orderDue;
import 'bill_pdf.dart';
import 'customer_messages.dart';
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

class _BillDetail extends ConsumerStatefulWidget {
  const _BillDetail({required this.bill});
  final Bill bill;

  @override
  ConsumerState<_BillDetail> createState() => _BillDetailState();
}

class _BillDetailState extends ConsumerState<_BillDetail> {
  Bill get bill => widget.bill;

  /// The step being saved. Until the screen shows it, the status buttons do nothing:
  /// a second tap would be made from the old copy, and the rules would refuse it.
  OrderStatus? _moving;
  Timer? _movingTimeout;

  @override
  void didUpdateWidget(covariant _BillDetail old) {
    super.didUpdateWidget(old);
    if (_moving != null && bill.status == _moving) _stopMoving();
  }

  @override
  void dispose() {
    _movingTimeout?.cancel();
    super.dispose();
  }

  void _stopMoving() {
    _movingTimeout?.cancel();
    _movingTimeout = null;
    _moving = null;
  }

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

  Future<void> _receive(
    BuildContext context,
    WidgetRef ref, {
    String title = 'Receive payment',
    String action = 'Add payment',
  }) async {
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
  Future<bool> _deliver(BuildContext context, WidgetRef ref) async {
    final choice = await showClaritySheet<({Payment? payment})>(context, (_) => _DeliverSheet(bill: bill));
    if (choice == null || !context.mounted) return false;
    final now = DateTime.now();
    final p = choice.payment;
    final next = bill.copyWith(
      status: OrderStatus.delivered,
      deliveryDate: () => DateTime(now.year, now.month, now.day),
      payments: p == null ? null : [...bill.payments, p],
    );
    if (!await _update(context, ref, next)) return false;
    if (!context.mounted) return true;
    Motion.confirm();
    toast(
      context,
      next.hasDue ? 'Delivered. ${money(next.balance)} still due.' : 'Delivered and paid. The bill is ready.',
      actionLabel: 'Share bill',
      onAction: () => _sharePdf(context, ref),
    );
    return true;
  }

  Future<void> _setStatus(BuildContext context, WidgetRef ref, OrderStatus s) async {
    if (s == bill.status || _moving != null) return;
    final from = bill;
    setState(() => _moving = s);
    // A delivered bill is the customer's bill: one stray tap mustn't make it an order again.
    if (from.status == OrderStatus.delivered) {
      final ok = await confirm(
        context,
        title: 'Move ${from.billNo} back to ${s.label}?',
        message: 'It was delivered. Moving it back makes it an order again. Its payments stay as they are.',
        action: 'Move back',
      );
      if (!mounted) return;
      if (!ok || !context.mounted) {
        setState(_stopMoving);
        return;
      }
    }
    final bool saved;
    if (s == OrderStatus.delivered) {
      saved = await _deliver(context, ref);
    } else {
      Motion.tick();
      // No "let them know?" question here: while the order is Ready, a button
      // under the status track sends the message when the shop wants to.
      saved = await _update(context, ref, from.copyWith(status: s));
    }
    if (!mounted) return;
    if (!saved || bill.status == s) {
      setState(_stopMoving);
    } else {
      // The phone's copy normally shows the change within a moment; never stay stuck.
      _movingTimeout?.cancel();
      _movingTimeout = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(_stopMoving);
      });
    }
  }

  Future<void> _whatsAppReady(BuildContext context, WidgetRef ref) => sendReadyMessage(context, ref, bill);

  Future<void> _whatsAppDue(BuildContext context, WidgetRef ref) async {
    final shop = ref.loaded(settingsProvider) ?? await ref.read(settingsRepositoryProvider).get();
    if (!context.mounted) return;
    await openWhatsApp(
      context,
      bill.customerMobile,
      paymentReminder(bill, shop, ref.read(reminderStyleProvider), ref.read(reminderCustomProvider)),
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
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final b = bill;
    final steps = OrderStatus.values;
    final current = steps.indexOf(b.status);
    final due = orderDue(b);
    final billed = b.isBilled;
    final mobile = b.customerMobile.trim().isNotEmpty;
    final paidSoft = dark ? const Color(0xFF173528) : const Color(0xFFE4F3EA);
    // The order's next step, as the main button until it's delivered.
    final (String, OrderStatus)? nextStep = switch (b.status) {
      OrderStatus.ordered => ('Send to lab', OrderStatus.inLab),
      OrderStatus.inLab => ('Mark ready', OrderStatus.ready),
      OrderStatus.ready => ('Deliver', OrderStatus.delivered),
      OrderStatus.delivered => null,
    };
    // Paid / Partly paid / Unpaid, as stamped on the bill.
    final (tagFg, tagBg) = !b.priced
        ? (c.secondary, c.field)
        : (!b.hasDue ? (c.paid, paidSoft) : (billed ? (c.due, c.dueSoft) : (c.secondary, c.field)));
    BoxDecoration card() => BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card));

    final hero = Container(
      padding: const EdgeInsets.fromLTRB(22, 18, 18, 20),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(CRadius.hero),
        boxShadow: dark
            ? null
            : [
                BoxShadow(color: c.shadow.withValues(alpha: 0.04), blurRadius: 2, offset: const Offset(0, 1)),
                BoxShadow(color: c.shadow.withValues(alpha: 0.05), blurRadius: 30, offset: const Offset(0, 10)),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  !b.hasDue ? 'TOTAL' : (billed ? 'BALANCE DUE' : 'TO PAY ON PICK-UP'),
                  style: inter(13, c.secondary, weight: FontWeight.w600, spacing: 0.6),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: tagBg, borderRadius: BorderRadius.circular(999)),
                child: Text(b.paymentLabel, style: inter(13, tagFg, weight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: AnimatedNumber(
              value: b.hasDue ? b.balance : b.total,
              format: money,
              style: inter(
                44,
                b.isDue ? c.due : c.ink,
                weight: FontWeight.w600,
                spacing: -1.6,
                height: 1.15,
              ).copyWith(fontFeatures: clarityTabular),
            ),
          ),
          if (b.priced) ...[
            const SizedBox(height: 10),
            Semantics(
              label: '${money(b.paid)} of ${money(b.total)} paid',
              child: ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: (b.paid / b.total).clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: c.track,
                    color: c.paid,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            !b.priced
                ? 'Add prices with ✎ Edit when they’re known'
                : b.hasDue
                ? 'of ${money(b.total)} · ${money(b.paid)} paid'
                : 'Fully paid${billed && b.deliveryDate != null ? ' · delivered ${formatDate(b.deliveryDate!)}' : ''}',
            style: inter(14, c.secondary).copyWith(fontFeatures: clarityTabular),
          ),
        ],
      ),
    );

    // Once delivered, a line that says where the bill stands.
    final Widget? stamp = !billed || !b.priced
        ? null
        : !b.hasDue
        ? Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(color: paidSoft, borderRadius: BorderRadius.circular(16)),
            child: Row(
              children: [
                IconTile(
                  icon: const Icon(Icons.check_rounded, color: Colors.white, size: 18),
                  color: c.paid,
                  size: 32,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Delivered and paid', style: inter(15, c.paid, weight: FontWeight.w600)),
                      Text(
                        'The bill is ready to share with ${b.customerName.split(' ').first}.',
                        style: inter(13.5, c.paid),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        : Container(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            decoration: BoxDecoration(color: c.dueSoft, borderRadius: BorderRadius.circular(16)),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: c.due, shape: BoxShape.circle),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      '${b.deliveryDate == null ? 'Delivered' : 'Delivered ${formatDate(b.deliveryDate!)}'}. '
                      '${money(b.balance)} still to collect.',
                      style: inter(14.5, c.due, weight: FontWeight.w500).copyWith(fontFeatures: clarityTabular),
                    ),
                  ),
                ),
                if (mobile) TopBarButton(label: 'Remind', bold: true, onPressed: () => _whatsAppDue(context, ref)),
              ],
            ),
          );

    final customer = ClarityGroup(
      children: [
        InkWell(
          onTap: () => context.push('/customers/${b.customerId}'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
            child: Row(
              children: [
                InitialsAvatar(name: b.customerName, size: 44),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        b.customerName,
                        style: inter(16, c.ink, weight: FontWeight.w500),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        [if (mobile) b.customerMobile, formatDate(b.date)].join(' · '),
                        style: inter(14, c.secondary).copyWith(fontFeatures: clarityTabular),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (mobile) ...[
                  _SoftIcon(
                    icon: Icons.call_outlined,
                    tooltip: 'Call ${b.customerName}',
                    onTap: () => callNumber(context, b.customerMobile),
                  ),
                  const SizedBox(width: 8),
                  _SoftIcon(
                    icon: Icons.chat_bubble_outline_rounded,
                    tooltip: 'WhatsApp ${b.customerName}',
                    onTap: () => openWhatsApp(context, b.customerMobile),
                  ),
                ] else
                  Icon(Icons.chevron_right_rounded, size: 22, color: c.secondary.withValues(alpha: 0.6)),
              ],
            ),
          ),
        ),
      ],
    );

    final status = Container(
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 12),
      decoration: card(),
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
                    color: b.status == OrderStatus.delivered ? c.paid : c.accent,
                    onTap: () => _setStatus(context, ref, steps[i]),
                  ),
                ),
            ],
          ),
          // Ready: tell the customer, when the shop chooses to.
          if (b.status == OrderStatus.ready) ...[
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FilledButton.icon(
                onPressed: mobile ? () => _whatsAppReady(context, ref) : null,
                style: FilledButton.styleFrom(
                  backgroundColor: c.accentSoft,
                  foregroundColor: c.accentText,
                  disabledBackgroundColor: c.field,
                  disabledForegroundColor: c.secondary,
                  elevation: 0,
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  textStyle: inter(15, c.accentText, weight: FontWeight.w600),
                ),
                icon: const Icon(Icons.chat_bubble_outline_rounded, size: 19),
                label: const Text('Send “ready” message'),
              ),
            ),
            if (!mobile)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'No mobile number saved for ${b.customerName}.',
                  textAlign: TextAlign.center,
                  style: inter(13, c.secondary),
                ),
              ),
          ] else if (b.status != OrderStatus.delivered) ...[
            const SizedBox(height: 10),
            Text('Tap a step to set it', textAlign: TextAlign.center, style: inter(13, c.secondary)),
          ],
        ],
      ),
    );

    final items = Container(
      decoration: card(),
      child: Column(
        children: [
          for (var i = 0; i < b.items.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, indent: 16, color: c.hairline),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(b.items[i].name, style: inter(16, c.ink, weight: FontWeight.w500)),
                        Text(
                          '${b.items[i].qty} × ${money(b.items[i].rate)}',
                          style: inter(14, c.secondary).copyWith(fontFeatures: clarityTabular),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    money(b.items[i].amount),
                    style: inter(16, c.ink, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
                  ),
                ],
              ),
            ),
          ],
          if (b.items.isNotEmpty) Divider(height: 1, thickness: 1, indent: 16, endIndent: 16, color: c.hairline),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Column(
              children: [
                if (b.items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text('No items yet', style: inter(15, c.secondary)),
                    ),
                  ),
                ClarityKeyValue('Subtotal', money(b.subtotal)),
                if (b.discountAmount > 0)
                  ClarityKeyValue(
                    'Discount${b.discountType == DiscountType.percent ? ' (${b.discountValue.toStringAsFixed(0)}%)' : ''}',
                    '− ${money(b.discountAmount)}',
                  ),
                ClarityKeyValue('Total', money(b.total), strong: true),
              ],
            ),
          ),
        ],
      ),
    );

    final payments = Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
      decoration: card(),
      child: Column(
        children: [
          if (b.payments.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('No payment received yet', style: inter(15, c.secondary)),
              ),
            ),
          for (final p in b.payments)
            ClarityKeyValue('${formatDate(p.date)} · ${p.mode.label}', money(p.amount), color: c.paid),
          Divider(height: 14, thickness: 1, color: c.hairline),
          ClarityKeyValue(
            !b.hasDue ? 'Balance' : (billed ? 'Balance due' : 'To pay on pick-up'),
            b.hasDue ? money(b.balance) : 'Nil',
            strong: true,
            color: !b.hasDue ? c.paid : (billed ? c.due : null),
          ),
        ],
      ),
    );

    final Widget bottom = billed
        // The bill: get it to the customer, and settle what's owed.
        ? (b.hasDue
              ? Row(
                  children: [
                    _SquareButton(
                      icon: Icons.file_download_outlined,
                      tooltip: 'Download PDF',
                      onTap: () => _download(context, ref),
                    ),
                    const SizedBox(width: 8),
                    _SquareButton(
                      icon: Icons.ios_share_rounded,
                      tooltip: 'Share bill',
                      onTap: () => _sharePdf(context, ref),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ClarityButton(
                        label: 'Mark as paid',
                        onPressed: () => _receive(context, ref, title: 'Mark as paid', action: 'Mark as paid'),
                      ),
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: _WideButton(
                        icon: Icons.file_download_outlined,
                        label: 'Download',
                        plain: true,
                        onTap: () => _download(context, ref),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _WideButton(
                        icon: Icons.ios_share_rounded,
                        label: 'Share bill',
                        onTap: () => _sharePdf(context, ref),
                      ),
                    ),
                  ],
                ))
        // The order: take money any time, and move it on a step.
        : Row(
            children: [
              if (b.hasDue) ...[
                Expanded(
                  child: ClarityButton(
                    label: 'Take payment',
                    kind: ClarityButtonKind.plain,
                    onPressed: () => _receive(context, ref, title: 'Take payment'),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: _WideButton(
                  icon: nextStep!.$2 == OrderStatus.delivered ? Icons.handshake_outlined : Icons.arrow_forward_rounded,
                  label: nextStep.$1,
                  trailingIcon: true,
                  onTap: () => _setStatus(context, ref, nextStep.$2),
                ),
              ),
            ],
          );

    return ClarityPage(
      actions: [
        _SoftIcon(
          icon: Icons.edit_outlined,
          tooltip: 'Edit',
          plain: true,
          onTap: () => context.push('/bills/${b.id}/edit'),
        ),
        const SizedBox(width: 8),
        PopupMenuButton<String>(
          tooltip: 'More',
          color: c.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CRadius.card)),
          position: PopupMenuPosition.under,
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
              _menuItem(context, 'share', Icons.ios_share_rounded, 'Share order as PDF'),
              _menuItem(context, 'download', Icons.file_download_outlined, 'Download order PDF'),
            ],
            _menuItem(context, 'print', Icons.print_outlined, 'Print'),
            if (b.isDue && mobile)
              _menuItem(context, 'due', Icons.chat_bubble_outline_rounded, 'Message: payment reminder'),
            const PopupMenuDivider(),
            _menuItem(context, 'delete', Icons.delete_outline_rounded, 'Delete order', danger: true),
          ],
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle),
            child: Icon(Icons.more_horiz_rounded, color: c.ink, size: 22),
          ),
        ),
      ],
      bottom: bottom,
      children: [
        Semantics(
          header: true,
          child: Text(
            b.billNo,
            style: inter(
              32,
              c.ink,
              weight: FontWeight.w700,
              spacing: -1,
              height: 1.15,
            ).copyWith(fontFeatures: clarityTabular),
          ),
        ),
        const SizedBox(height: 4),
        Text('${billed ? 'Bill' : 'Order'} · ${formatDate(b.date)}', style: inter(15, c.secondary)),
        const SizedBox(height: 18),
        if (b.hasTemporaryNumber)
          const AfterDelay(
            child: Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: ClarityNotice(
                icon: Icons.cloud_off_outlined,
                text:
                    'Saved offline with a temporary number. The permanent order number is given automatically '
                    'when you’re back online.',
              ),
            ),
          ),
        FadeSlideIn(child: hero),
        if (stamp != null) ...[const SizedBox(height: 12), stamp],
        const SizedBox(height: 12),
        customer,
        ClaritySectionLabel(
          'Order status',
          trailing: due == null
              ? (billed && b.deliveryDate != null
                    ? Text(
                        'Delivered ${formatDate(b.deliveryDate!)}',
                        style: inter(14, c.paid, weight: FontWeight.w600),
                      )
                    : null)
              : Text(
                  due.text,
                  style: inter(14, due.late ? c.due : (due.today ? c.waiting : c.accentText), weight: FontWeight.w600),
                ),
        ),
        status,
        if (b.prescriptionId != null) ...[
          const ClaritySectionLabel('Eye power'),
          _OrderPower(prescriptionId: b.prescriptionId!, bill: b),
        ],
        const ClaritySectionLabel('Items'),
        items,
        const ClaritySectionLabel('Payments'),
        payments,
        if (b.notes.isNotEmpty) ...[
          const ClaritySectionLabel('Private notes'),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
            decoration: card(),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline_rounded, size: 18, color: c.secondary),
                const SizedBox(width: 10),
                Expanded(child: Text(b.notes, style: inter(15, c.ink, height: 1.45))),
              ],
            ),
          ),
        ],
      ],
    );
  }

  PopupMenuItem<String> _menuItem(
    BuildContext context,
    String value,
    IconData icon,
    String label, {
    bool danger = false,
  }) {
    final c = Clarity.of(context);
    final color = danger ? c.due : c.ink;
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 14),
          Text(label, style: inter(16, color, weight: danger ? FontWeight.w500 : FontWeight.w400)),
        ],
      ),
    );
  }
}

/// A round 40dp button: soft blue (call, WhatsApp) or white (edit).
class _SoftIcon extends StatelessWidget {
  const _SoftIcon({required this.icon, required this.tooltip, required this.onTap, this.plain = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool plain;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: plain ? c.surface : c.accentSoft,
        fixedSize: const Size.square(40),
        minimumSize: const Size.square(40),
      ),
      icon: Icon(icon, size: 19, color: plain ? c.ink : c.accentText),
    );
  }
}

/// A 56dp square white button with an icon, beside the main one.
class _SquareButton extends StatelessWidget {
  const _SquareButton({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: c.surface,
        fixedSize: const Size.square(56),
        minimumSize: const Size.square(56),
        side: BorderSide(color: c.ink.withValues(alpha: 0.08)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CRadius.button)),
      ),
      icon: Icon(icon, size: 22, color: c.ink),
    );
  }
}

/// A 56dp button with an icon and a label: blue, or white when [plain].
class _WideButton extends StatelessWidget {
  const _WideButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.plain = false,
    this.trailingIcon = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool plain;
  final bool trailingIcon;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final fg = plain ? c.ink : c.onAccent;
    return FilledButton.icon(
      onPressed: onTap,
      iconAlignment: trailingIcon ? IconAlignment.end : IconAlignment.start,
      style: FilledButton.styleFrom(
        backgroundColor: plain ? c.surface : c.accent,
        foregroundColor: fg,
        elevation: 0,
        minimumSize: const Size.fromHeight(56),
        side: plain ? BorderSide(color: c.ink.withValues(alpha: 0.08)) : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CRadius.button)),
        textStyle: inter(17, fg, weight: FontWeight.w600, spacing: -0.1),
      ),
      icon: Icon(icon, size: 20),
      label: Text(label),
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
    required this.color,
    required this.onTap,
  });
  final String label;
  final bool done;
  final bool active;
  final bool first;
  final bool last;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final off = c.track;
    return Semantics(
      button: true,
      selected: active,
      label: 'Set status $label',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              SizedBox(
                height: 24,
                child: Row(
                  children: [
                    Expanded(child: Container(height: 3, color: first ? Colors.transparent : (done ? color : off))),
                    AnimatedContainer(
                      duration: Motion.medium,
                      curve: Motion.enter,
                      width: done ? 24 : 16,
                      height: done ? 24 : 16,
                      decoration: BoxDecoration(
                        color: done ? color : c.surface,
                        shape: BoxShape.circle,
                        border: done ? null : Border.all(color: off, width: 2),
                      ),
                      child: done ? const Icon(Icons.check_rounded, size: 15, color: Colors.white) : null,
                    ),
                    Expanded(
                      child: Container(height: 3, color: last ? Colors.transparent : (done && !active ? color : off)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                style: inter(
                  13,
                  active ? c.ink : (done ? c.secondary : c.secondary.withValues(alpha: 0.7)),
                  weight: active ? FontWeight.w600 : FontWeight.w500,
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
/// Until delivery, "Order lenses" sends the power to a supplier in stock form, and a
/// line says when that form differs from the prescription (FR-ORD-18).
class _OrderPower extends ConsumerWidget {
  const _OrderPower({required this.prescriptionId, required this.bill});
  final String prescriptionId;
  final Bill bill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    final rx = ref.watch(prescriptionProvider(prescriptionId));
    final p = rx.value;
    final lensPower = p != null && hasLensPower(p);
    final orderable = lensPower && bill.status != OrderStatus.delivered;
    final note = lensPower ? lensOrderNote(p.right, p.left) : null;
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(CRadius.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: p == null ? null : () => context.push('/prescriptions/$prescriptionId'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 14),
          child: p == null
              ? (rx.isLoading
                    ? const SizedBox(height: 80)
                    : Text(
                        rx.hasError ? 'Couldn’t load the prescription.' : 'Its prescription was deleted.',
                        style: inter(15, c.secondary),
                      ))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.rxNo, style: inter(16, c.ink, weight: FontWeight.w600)),
                              Text(formatDate(p.date), style: inter(14, c.secondary)),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, size: 22, color: c.secondary.withValues(alpha: 0.6)),
                      ],
                    ),
                    Divider(height: 22, thickness: 1, color: c.hairline, endIndent: 6),
                    p.hasPower
                        ? Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: PowerTable(right: p.right, left: p.left, compact: true),
                          )
                        : Text('Photo only. Tap to see it.', style: inter(15, c.secondary)),
                    if (p.ipdDistance case final ipd?) ...[
                      const SizedBox(height: 8),
                      Text(
                        'IPD ${ipd.toStringAsFixed(ipd % 1 == 0 ? 0 : 1)} mm',
                        style: inter(14, c.secondary).copyWith(fontFeatures: clarityTabular),
                      ),
                    ],
                    if (note != null) ...[
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: Icon(Icons.swap_horiz_rounded, size: 18, color: c.accentText),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              note,
                              style: inter(14, c.accentText, height: 1.4).copyWith(fontFeatures: clarityTabular),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (orderable) ...[
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilledButton.icon(
                          onPressed: () => showLensOrderSheet(context, bill: bill, rx: p),
                          style: FilledButton.styleFrom(
                            backgroundColor: c.accentSoft,
                            foregroundColor: c.accentText,
                            elevation: 0,
                            minimumSize: const Size.fromHeight(44),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            textStyle: inter(15, c.accentText, weight: FontWeight.w600),
                          ),
                          icon: const Icon(Icons.outbox_rounded, size: 19),
                          label: const Text('Order lenses'),
                        ),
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
    final c = Clarity.of(context);
    final b = widget.bill;
    final v = _value;
    final tooMuch = v != null && v > b.balance + 0.009;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(
              'Deliver ${b.billNo}',
              subtitle: b.hasDue
                  ? '${b.customerName} has ${money(b.balance)} to pay.'
                  : '${b.customerName} has paid in full. Delivering makes this the bill.',
            ),
            if (b.hasDue) ...[
              const SizedBox(height: 18),
              AmountField(
                controller: _amount,
                label: 'Collected now',
                errorText: tooMuch ? 'More than the ${money(b.balance)} to pay' : null,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              FullAmountChip(amount: b.balance, onTap: () => setState(() => _amount.text = _plain(b.balance))),
              const SizedBox(height: 18),
              const FieldCaption('Paid by'),
              ClaritySegmented<PaymentMode>(
                values: PaymentMode.values,
                selected: _mode,
                label: (m) => m.label,
                onChanged: (m) => setState(() => _mode = m),
              ),
              const SizedBox(height: 22),
              ClarityButton(
                label: v == null || tooMuch
                    ? 'Collect and deliver'
                    : (v >= b.balance - 0.009 ? 'Collect ${money(v)} and deliver' : 'Collect ${money(v)}, rest due'),
                onPressed: v == null || tooMuch
                    ? null
                    : () => Navigator.pop(context, (payment: Payment(amount: v, mode: _mode, date: DateTime.now()))),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.pop(context, (payment: null)),
                style: TextButton.styleFrom(
                  foregroundColor: c.due,
                  minimumSize: const Size.fromHeight(48),
                  textStyle: inter(16, c.due, weight: FontWeight.w600),
                ),
                child: Text('Deliver, ${money(b.balance)} to be paid later'),
              ),
            ] else ...[
              const SizedBox(height: 22),
              ClarityButton(label: 'Deliver', onPressed: () => Navigator.pop(context, (payment: null))),
            ],
          ],
        ),
      ),
    );
  }
}

/// Tells the customer on WhatsApp that their order is ready, with any balance
/// (wording in customer_messages.dart). Sent from the order's page and from its
/// card on the Orders tab.
Future<void> sendReadyMessage(BuildContext context, WidgetRef ref, Bill bill) async {
  final shop = ref.loaded(settingsProvider) ?? await ref.read(settingsRepositoryProvider).get();
  if (!context.mounted) return;
  await openWhatsApp(
    context,
    bill.customerMobile,
    readyMessage(bill, shop, ref.read(readyStyleProvider), ref.read(readyCustomProvider)),
  );
}
