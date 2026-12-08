import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/optics.dart';
import '../../core/theme.dart';
import '../../data/models/customer.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/contact_actions.dart';
import '../billing/bills_screen.dart' show BillRow;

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
      message: '${along.isEmpty ? '' : 'Their ${along.join(' and ')} go too. '}'
          'You can restore them from Trash in Settings for 30 days.',
    );
    if (!ok) return;
    final trash = ref.read(trashRepositoryProvider);
    final customers = ref.read(customerRepositoryProvider);
    if (!context.mounted || !await runWithProgress(context, 'Moving to Trash…', () => customers.delete(customer.id))) return;
    if (context.mounted) {
      toast(context, 'Moved to Trash', actionLabel: 'Undo', onAction: () => trash.restore(customer.id));
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final c = customer;
    final rxs = ref.watch(customerPrescriptionsProvider(c.id)).value ?? const [];
    final bills = ref.watch(customerBillsProvider(c.id)).value ?? const [];
    final due = bills.where((b) => b.isDue).fold(0.0, (s, b) => s + b.balance);
    final spent = bills.fold(0.0, (s, b) => s + b.total);
    final meta = [
      if (c.ageNow != null) '${c.ageNow} yrs',
      if (c.gender.isNotEmpty) c.genderLabel,
      if (c.city.isNotEmpty) c.city,
    ].join('  ·  ');

    return PageScaffold(
      title: c.name,
      large: false,
      actions: [
        IconButton(tooltip: 'Edit', onPressed: () => context.push('/customers/${c.id}/edit'), icon: const Icon(Icons.edit_outlined)),
        PopupMenuButton<String>(
          tooltip: 'More',
          onSelected: (v) {
            if (v == 'delete') _delete(context, ref, rxCount: rxs.length, billCount: bills.length);
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'delete', child: Text('Delete customer', style: TextStyle(color: t.danger))),
          ],
        ),
      ],
      bottomBar: BottomActionBar(
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () => context.push('/prescriptions/new?customerId=${c.id}'),
                icon: const Icon(Icons.remove_red_eye_outlined, size: 20),
                label: const Text('New Rx'),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => context.push('/bills/new?customerId=${c.id}'),
                icon: const Icon(Icons.add_rounded, size: 20),
                label: const Text('New order'),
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
              FadeSlideIn(
                child: Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Avatar(c.initials, size: 52),
                          const SizedBox(width: Space.lg),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(c.mobile.isEmpty ? 'No mobile number' : '+91 ${c.mobile}',
                                    style: context.text.titleMedium?.copyWith(
                                        fontFeatures: tabular, color: c.mobile.isEmpty ? t.textTertiary : null)),
                                if (meta.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(meta, style: context.text.bodyMedium),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (c.mobile.isNotEmpty) ...[
                      const SizedBox(height: Space.lg),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => callNumber(context, c.mobile),
                              icon: const Icon(Icons.call_outlined, size: 19),
                              label: const Text('Call'),
                            ),
                          ),
                          const SizedBox(width: Space.sm),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => openWhatsApp(context, c.mobile),
                              icon: const Icon(Icons.chat_bubble_outline_rounded, size: 19),
                              label: const Text('WhatsApp'),
                            ),
                          ),
                        ],
                      ),
                      ],
                      if (c.dob != null || c.address.isNotEmpty) const SizedBox(height: Space.md),
                      if (c.dob != null) _Detail(Icons.cake_outlined, 'Born ${formatDate(c.dob!)}'),
                      if (c.address.isNotEmpty)
                        _Detail(Icons.home_outlined, c.address),
                      if (c.notes.isNotEmpty) ...[
                        const SizedBox(height: Space.md),
                        Note(text: c.notes, icon: Icons.sticky_note_2_outlined),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Space.md),
              FadeSlideIn(
                index: 1,
                child: Panel(
                  padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md + 2),
                  child: Row(
                    children: [
                      Expanded(child: _Figure(label: 'Total spent', value: money(spent))),
                      Container(width: 1, height: 34, color: t.border),
                      const SizedBox(width: Space.lg),
                      Expanded(
                        child: _Figure(
                          label: due > 0 ? 'Balance due' : 'Balance',
                          value: due > 0 ? money(due) : 'Nil',
                          color: due > 0 ? t.danger : t.success,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SectionLabel('Prescriptions · ${rxs.length}'),
              FadeSlideIn(
                index: 2,
                child: rxs.isEmpty
                    ? Panel(child: Text('No prescriptions recorded yet.', style: context.text.bodyMedium))
                    : Group(
                        children: [
                          for (final rx in rxs)
                            InkWell(
                              onTap: () => context.push('/prescriptions/${rx.id}'),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 14),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Text(rx.rxNo, style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                                              const SizedBox(width: Space.sm),
                                              Text(formatDate(rx.date), style: context.text.bodyMedium),
                                              if (rx.photoPaths.isNotEmpty) ...[
                                                const SizedBox(width: Space.sm),
                                                Icon(Icons.image_outlined, size: 16, color: t.textTertiary),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 4),
                                          Text('R  ${Optics.summary(rx.right)}',
                                              style: context.text.bodyMedium?.copyWith(fontFeatures: tabular)),
                                          Text('L  ${Optics.summary(rx.left)}',
                                              style: context.text.bodyMedium?.copyWith(fontFeatures: tabular)),
                                        ],
                                      ),
                                    ),
                                    Icon(Icons.chevron_right_rounded, color: t.textTertiary),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
              SectionLabel('Orders · ${bills.length}'),
              FadeSlideIn(
                index: 3,
                child: bills.isEmpty
                    ? Panel(child: Text('No orders yet.', style: context.text.bodyMedium))
                    : Group(children: [for (final b in bills) BillRow(bill: b, showCustomer: false)]),
              ),
              const SizedBox(height: Space.xl),
              Center(child: Text('Customer since ${formatDate(c.createdAt)}', style: context.text.bodySmall)),
            ],
          ),
        ),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.text.bodySmall),
          const SizedBox(height: 2),
          Text(value, style: context.text.titleLarge?.copyWith(color: color, fontFeatures: tabular)),
        ],
      );
}

/// An icon and a line of the customer's details (date of birth, address).
class _Detail extends StatelessWidget {
  const _Detail(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.sm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: context.tokens.textTertiary),
        const SizedBox(width: Space.sm),
        Expanded(child: Text(text, style: context.text.bodyMedium)),
      ],
    ),
  );
}
