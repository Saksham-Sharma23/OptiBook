import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/optics.dart';
import '../../data/models/bill.dart';
import '../../data/models/customer.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/contact_actions.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/power_grid.dart' show PowerTable;
import '../orders/orders_screen.dart' show orderItems;

class CustomerDetailScreen extends ConsumerWidget {
  const CustomerDetailScreen({super.key, required this.customerId});
  final String customerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return detailPage<Customer>(
      value: ref.watch(customerProvider(customerId)),
      notFound: 'Customer not found',
      icon: Icons.person_off_outlined,
      builder: (c) => _CustomerDetail(customer: c),
    );
  }
}

class _CustomerDetail extends ConsumerWidget {
  const _CustomerDetail({required this.customer});
  final Customer customer;

  Future<void> _delete(BuildContext context, WidgetRef ref, {required int rxCount, required int billCount}) async {
    String n(int count, String what) => '$count $what${count == 1 ? '' : 's'}';
    final along = [if (rxCount > 0) n(rxCount, 'prescription'), if (billCount > 0) n(billCount, 'bill')];
    final ok = await confirm(
      context,
      title: 'Delete ${customer.name}?',
      message:
          '${along.isEmpty ? '' : 'Their ${along.join(' and ')} go too. '}'
          'You can restore them from Trash in Settings for 30 days.',
    );
    if (!ok) return;
    final trash = ref.read(trashRepositoryProvider);
    final customers = ref.read(customerRepositoryProvider);
    if (!context.mounted) return;
    if (!await runWithProgress(context, 'Moving to Trash…', () => customers.delete(customer.id))) return;
    if (context.mounted) {
      toast(context, 'Moved to Trash', actionLabel: 'Undo', onAction: () => trash.restore(customer.id));
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cl = Clarity.of(context);
    final c = customer;
    final rxs = ref.watch(customerPrescriptionsProvider(c.id)).value ?? const [];
    final bills = ref.watch(customerBillsProvider(c.id)).value ?? const [];
    final due = bills.where((b) => b.isDue).fold(0.0, (s, b) => s + b.balance);
    final spent = bills.fold(0.0, (s, b) => s + b.total);
    final mobile = c.mobile.trim().isNotEmpty;
    final meta = [
      mobile ? _spaced(c.mobile) : 'No mobile number',
      if (c.ageNow != null) '${c.ageNow} yrs',
      if (c.gender.isNotEmpty) c.genderLabel,
      if (c.city.isNotEmpty) c.city,
    ].join(' · ');
    BoxDecoration card() => BoxDecoration(color: cl.surface, borderRadius: BorderRadius.circular(CRadius.card));
    final latest = rxs.firstOrNull;
    final hasDetails = c.dob != null || c.address.isNotEmpty || c.altMobile.isNotEmpty || c.notes.isNotEmpty;

    return ClarityPage(
      actions: [
        IconButton(
          tooltip: 'Edit',
          onPressed: () => context.push('/customers/${c.id}/edit'),
          style: IconButton.styleFrom(
            backgroundColor: cl.surface,
            fixedSize: const Size.square(40),
            minimumSize: const Size.square(40),
          ),
          icon: Icon(Icons.edit_outlined, size: 19, color: cl.ink),
        ),
        const SizedBox(width: 8),
        PopupMenuButton<String>(
          tooltip: 'More',
          color: cl.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CRadius.card)),
          position: PopupMenuPosition.under,
          onSelected: (v) {
            if (v == 'delete') _delete(context, ref, rxCount: rxs.length, billCount: bills.length);
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'delete',
              child: Row(
                children: [
                  Icon(Icons.delete_outline_rounded, size: 20, color: cl.due),
                  const SizedBox(width: 14),
                  Text('Delete customer', style: inter(16, cl.due, weight: FontWeight.w500)),
                ],
              ),
            ),
          ],
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: cl.surface, shape: BoxShape.circle),
            child: Icon(Icons.more_horiz_rounded, color: cl.ink, size: 22),
          ),
        ),
      ],
      children: [
        const SizedBox(height: 4),
        FadeSlideIn(
          child: Column(
            children: [
              InitialsAvatar(name: c.name, size: 88),
              const SizedBox(height: 14),
              Semantics(
                header: true,
                child: Text(
                  c.name,
                  textAlign: TextAlign.center,
                  style: inter(26, cl.ink, weight: FontWeight.w700, spacing: -0.7, height: 1.2),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                meta,
                textAlign: TextAlign.center,
                style: inter(
                  15,
                  mobile ? cl.secondary : cl.secondary.withValues(alpha: 0.75),
                ).copyWith(fontFeatures: clarityTabular),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        FadeSlideIn(
          index: 1,
          child: Row(
            children: [
              _Action(
                icon: Icons.call_outlined,
                label: 'Call',
                onTap: mobile ? () => callNumber(context, c.mobile) : null,
              ),
              _Action(
                icon: Icons.chat_bubble_outline_rounded,
                label: 'WhatsApp',
                onTap: mobile ? () => openWhatsApp(context, c.mobile) : null,
              ),
              _Action(
                icon: Icons.remove_red_eye_outlined,
                label: 'New Rx',
                onTap: () => context.push('/prescriptions/new?customerId=${c.id}'),
              ),
              _Action(
                icon: Icons.add_rounded,
                label: 'New order',
                primary: true,
                onTap: () => context.push('/bills/new?customerId=${c.id}'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        FadeSlideIn(
          index: 2,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: card(),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _Figure(label: 'Total spent', value: money(spent)),
                  ),
                  VerticalDivider(width: 28, thickness: 1, color: cl.hairline),
                  Expanded(
                    child: _Figure(
                      label: due > 0 ? 'Balance due' : 'Balance',
                      value: due > 0 ? money(due) : 'Nil',
                      color: due > 0 ? cl.due : cl.paid,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (hasDetails) ...[
          const SizedBox(height: 12),
          ClarityGroup(
            children: [
              if (c.dob != null) ClarityRow(title: 'Born', value: formatDate(c.dob!)),
              if (c.altMobile.isNotEmpty) ClarityRow(title: 'Another mobile', value: _spaced(c.altMobile)),
              if (c.address.isNotEmpty) ClarityRow(title: 'Address', subtitle: c.address),
              if (c.notes.isNotEmpty)
                ClarityRow(
                  leading: Icon(Icons.lock_outline_rounded, size: 18, color: cl.secondary),
                  title: c.notes,
                  subtitle: 'Private note',
                ),
            ],
          ),
        ],
        ClaritySectionLabel('Prescriptions · ${rxs.length}'),
        if (latest == null)
          _EmptyCard('No prescriptions recorded yet.')
        else ...[
          Material(
            color: cl.surface,
            borderRadius: BorderRadius.circular(CRadius.card),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.push('/prescriptions/${latest.id}'),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 10, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(latest.rxNo, style: inter(16, cl.ink, weight: FontWeight.w600)),
                              Text('${formatDate(latest.date)} · latest', style: inter(14, cl.secondary)),
                            ],
                          ),
                        ),
                        if (latest.photoPaths.isNotEmpty) ...[
                          Icon(Icons.image_outlined, size: 18, color: cl.secondary),
                          const SizedBox(width: 6),
                        ],
                        Icon(Icons.chevron_right_rounded, size: 22, color: cl.secondary.withValues(alpha: 0.6)),
                      ],
                    ),
                    Divider(height: 22, thickness: 1, color: cl.hairline, endIndent: 6),
                    latest.hasPower
                        ? Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: PowerTable(right: latest.right, left: latest.left, compact: true),
                          )
                        : Text('Photo only. Tap to see it.', style: inter(15, cl.secondary)),
                  ],
                ),
              ),
            ),
          ),
          if (rxs.length > 1) ...[
            const SizedBox(height: 10),
            ClarityGroup(
              children: [
                for (final rx in rxs.skip(1))
                  ClarityRow(
                    title: '${rx.rxNo} · ${formatDate(rx.date)}',
                    titleWeight: FontWeight.w500,
                    subtitle: rx.hasPower
                        ? 'R ${Optics.summary(rx.right)}    L ${Optics.summary(rx.left)}'
                        : 'Photo only',
                    trailing: rx.photoPaths.isEmpty ? null : Icon(Icons.image_outlined, size: 18, color: cl.secondary),
                    chevron: true,
                    onTap: () => context.push('/prescriptions/${rx.id}'),
                  ),
              ],
            ),
          ],
        ],
        ClaritySectionLabel('Orders · ${bills.length}'),
        if (bills.isEmpty)
          _EmptyCard('No orders yet.')
        else
          ClarityGroup(children: [for (final b in bills) _OrderLine(bill: b)]),
        const SizedBox(height: 18),
        ClarityFootnote('Customer since ${formatDate(c.createdAt)}', center: true),
      ],
    );
  }

  /// "9898989898" → "98989 89898".
  static String _spaced(String mobile) {
    final m = mobile.trim();
    return RegExp(r'^\d{10}$').hasMatch(m) ? '${m.substring(0, 5)} ${m.substring(5)}' : m;
  }
}

/// One of the round shortcuts under the name: Call, WhatsApp, New Rx, New order.
class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap, this.primary = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final enabled = onTap != null;
    return Expanded(
      child: Opacity(
        opacity: enabled ? 1 : 0.4,
        child: Pressable(
          onTap: onTap,
          semanticLabel: label,
          borderRadius: BorderRadius.circular(CRadius.card),
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(color: primary ? c.accent : c.surface, shape: BoxShape.circle),
                    child: Icon(icon, size: 22, color: primary ? c.onAccent : c.accentText),
                  ),
                  const SizedBox(height: 6),
                  Text(label, style: inter(13, c.ink, weight: FontWeight.w500)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: inter(13.5, c.secondary, weight: FontWeight.w500)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: inter(
              22,
              color ?? c.ink,
              weight: FontWeight.w600,
              spacing: -0.5,
            ).copyWith(fontFeatures: clarityTabular),
          ),
        ),
      ],
    );
  }
}

/// One of the customer's orders: its number and status, the amount and what's left.
class _OrderLine extends StatelessWidget {
  const _OrderLine({required this.bill});
  final Bill bill;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final b = bill;
    final (state, color) = !b.priced
        ? ('No price yet', c.secondary)
        : !b.hasDue
        ? ('Paid', c.paid)
        : b.isBilled
        ? ('${money(b.balance)} due', c.due)
        : ('${money(b.balance)} on pick-up', c.secondary);
    return ClarityRow(
      title: b.billNo,
      titleWeight: FontWeight.w500,
      subtitle: '${b.status.label} · ${relativeDay(b.date)} · ${orderItems(b)}',
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            b.priced ? money(b.total) : '—',
            style: inter(16, c.ink, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
          ),
          Text(
            state,
            style: inter(13, color, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
          ),
        ],
      ),
      onTap: () => context.push('/bills/${b.id}'),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
      child: Text(text, style: inter(15, c.secondary)),
    );
  }
}
