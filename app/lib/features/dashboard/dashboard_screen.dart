import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/current_day.dart';
import '../../data/models/bill.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../core/router.dart' show shellScaffoldKey;
import '../account/app_menu.dart' show AccountAvatar;
import '../billing/bills_screen.dart' show BillRow;

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final stats = ref.watch(dashboardStatsProvider);
    final shop = ref.watch(settingsProvider).value;
    final recent = ref.watch(latestBillsProvider).value ?? const <Bill>[];

    return PageScaffold(
      title: shop?.name ?? 'OptiBook',
      subtitle: DateFormat('EEEE, d MMMM').format(ref.watch(currentDayProvider)),
      actions: [
        IconButton(
          tooltip: 'Your account',
          onPressed: () => context.push('/profile'),
          icon: const AccountAvatar(radius: 16),
        ),
      ],
      // The power calculator, Profile, Settings and About us live in the ☰ menu
      // (drawn over the whole app, see router.dart).
      onMenu: () => shellScaffoldKey.currentState?.openDrawer(),
      // Dues and order counts are counted by the server, not live: pull down to
      // count again (e.g. after a change on another phone).
      onRefresh: () => ref.refresh(billTotalsProvider.future),
      fab: FloatingActionButton.extended(
        heroTag: 'home-fab',
        onPressed: () => context.push('/bills/new'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New order'),
      ),
      slivers: [
        AsyncSliver(
          value: stats,
          builder: (s) => SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            sliver: SliverList.list(
              children: [
                FadeSlideIn(
                  child: Panel(
                    padding: const EdgeInsets.all(Space.xl - 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text("TODAY'S SALES", style: context.text.labelSmall),
                        const SizedBox(height: Space.sm),
                        AnimatedNumber(
                          value: s.todaySales,
                          format: money,
                          style: context.text.displaySmall?.copyWith(fontFeatures: tabular),
                        ),
                        const SizedBox(height: Space.lg),
                        Divider(color: t.border),
                        const SizedBox(height: Space.md),
                        Row(
                          children: [
                            Expanded(
                              child: _Figure(label: 'Collected', value: money(s.todayCollection)),
                            ),
                            Container(width: 1, height: 32, color: t.border),
                            const SizedBox(width: Space.lg),
                            Expanded(
                              child: _Figure(label: 'Orders', value: '${s.todayBills}'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SectionLabel('Needs attention'),
                FadeSlideIn(
                  index: 1,
                  child: Group(
                    children: [
                      GroupRow(
                        leading: _Dot(color: t.danger),
                        title: 'Pending dues',
                        subtitle: '${s.dueBills} unpaid bill${s.dueBills == 1 ? '' : 's'}',
                        trailing: Text(
                          money(s.pendingDues),
                          style: context.text.titleMedium?.copyWith(color: t.danger, fontFeatures: tabular),
                        ),
                        chevron: true,
                        onTap: () => context.go('/bills?filter=due'),
                      ),
                      GroupRow(
                        leading: _Dot(color: t.success),
                        title: 'Ready for pick-up',
                        subtitle: 'Call the customer',
                        trailing: Text(
                          '${s.readyOrders}',
                          style: context.text.titleMedium?.copyWith(fontFeatures: tabular),
                        ),
                        chevron: true,
                        onTap: () => context.go('/orders?filter=ready'),
                      ),
                      GroupRow(
                        leading: _Dot(color: t.info),
                        title: 'In progress',
                        subtitle: 'Ordered or at the lab',
                        trailing: Text(
                          '${s.inProgressOrders}',
                          style: context.text.titleMedium?.copyWith(fontFeatures: tabular),
                        ),
                        chevron: true,
                        onTap: () => context.go('/orders?filter=inProgress'),
                      ),
                    ],
                  ),
                ),
                const SectionLabel('Quick add'),
                FadeSlideIn(
                  index: 2,
                  child: Row(
                    children: [
                      Expanded(
                        child: _QuickAction(
                          icon: Icons.person_add_alt_outlined,
                          label: 'Customer',
                          onTap: () => context.push('/customers/new'),
                        ),
                      ),
                      const SizedBox(width: Space.sm),
                      Expanded(
                        child: _QuickAction(
                          icon: Icons.remove_red_eye_outlined,
                          label: 'Prescription',
                          onTap: () => context.push('/prescriptions/new'),
                        ),
                      ),
                      const SizedBox(width: Space.sm),
                      Expanded(
                        child: _QuickAction(
                          icon: Icons.calculate_outlined,
                          label: 'Calculator',
                          onTap: () => context.push('/calculator'),
                        ),
                      ),
                    ],
                  ),
                ),
                SectionLabel(
                  'Recent orders',
                  trailing: TextButton(onPressed: () => context.go('/orders?filter=all'), child: const Text('See all')),
                ),
                FadeSlideIn(
                  index: 3,
                  child: recent.isEmpty
                      ? const Panel(
                          child: EmptyState(
                            icon: Icons.receipt_long_outlined,
                            title: 'No orders yet',
                            message: 'Orders you take will appear here.',
                          ),
                        )
                      : Group(children: [for (final b in recent) BillRow(bill: b)]),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: context.text.bodySmall),
      const SizedBox(height: 2),
      Text(value, style: context.text.titleMedium?.copyWith(fontFeatures: tabular)),
    ],
  );
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 32,
    height: 32,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: color.withValues(alpha: 0.1), shape: BoxShape.circle),
    child: Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    ),
  );
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: t.border),
      ),
      child: Pressable(
        onTap: onTap,
        semanticLabel: 'New $label',
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.lg),
          child: Column(
            children: [
              Icon(icon, color: t.accent, size: 22),
              const SizedBox(height: Space.sm),
              Text(label, style: context.text.labelMedium?.copyWith(color: t.text)),
            ],
          ),
        ),
      ),
    );
  }
}
