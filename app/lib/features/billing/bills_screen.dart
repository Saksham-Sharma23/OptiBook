import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models/bill.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';

enum BillFilter {
  all('All'),
  due('Dues'),
  inProgress('In progress'),
  ready('Ready'),
  delivered('Delivered');

  const BillFilter(this.label);
  final String label;

  bool test(Bill b) => switch (this) {
        BillFilter.all => true,
        BillFilter.due => b.hasDue,
        BillFilter.inProgress => b.status == OrderStatus.ordered || b.status == OrderStatus.inLab,
        BillFilter.ready => b.status == OrderStatus.ready,
        BillFilter.delivered => b.status == OrderStatus.delivered,
      };
}

class BillsScreen extends ConsumerStatefulWidget {
  const BillsScreen({super.key, this.initialFilter = BillFilter.all});
  final BillFilter initialFilter;

  @override
  ConsumerState<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends ConsumerState<BillsScreen> {
  late BillFilter _filter = widget.initialFilter;
  String _query = '';

  @override
  void didUpdateWidget(covariant BillsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialFilter != widget.initialFilter) _filter = widget.initialFilter;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // Each filter reads its own targeted query instead of loading every bill.
    final bills = switch (_filter) {
      BillFilter.due => ref.watch(dueBillsProvider),
      BillFilter.inProgress || BillFilter.ready => ref.watch(openOrdersProvider),
      BillFilter.all || BillFilter.delivered => ref.watch(recentBillsProvider),
    };
    return PageScaffold(
      title: 'Bill Book',
      fab: FloatingActionButton.extended(
        heroTag: 'bills-fab',
        onPressed: () => context.push('/bills/new'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New bill'),
      ),
      slivers: [
        PagePad(bottom: Space.md, child: SearchField(hint: 'Name, mobile or bill number', onChanged: (v) => setState(() => _query = v))),
        SliverToBoxAdapter(
          child: FilterBar<BillFilter>(
            values: BillFilter.values,
            selected: _filter,
            label: (f) => f.label,
            onSelected: (f) => setState(() => _filter = f),
          ),
        ),
        AsyncSliver(
          value: bills,
          builder: (list) {
            final shown = list.where((b) => _filter.test(b) && b.matches(_query)).toList();
            final due = shown.where((b) => b.hasDue).fold(0.0, (s, b) => s + b.balance);
            final total = shown.fold(0.0, (s, b) => s + b.total);
            return SliverPadding(
              padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, 0),
              sliver: SliverToBoxAdapter(
                child: AnimatedSwitcher(
                  duration: Motion.medium,
                  switchInCurve: Motion.enter,
                  switchOutCurve: Motion.exit,
                  child: shown.isEmpty
                      ? Panel(
                          key: ValueKey('empty-$_filter'),
                          child: EmptyState(
                            icon: Icons.receipt_long_outlined,
                            title: list.isEmpty ? 'No bills yet' : 'Nothing here',
                            message: list.isEmpty ? 'Tap “New bill” to create your first bill.' : 'No bills match this filter.',
                          ),
                        )
                      : Column(
                          key: ValueKey('list-$_filter-$_query'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(left: Space.xs, bottom: Space.sm),
                              child: Text.rich(
                                TextSpan(children: [
                                  TextSpan(text: '${shown.length} bill${shown.length == 1 ? '' : 's'}  ·  ${money(total)}'),
                                  if (due > 0) ...[
                                    const TextSpan(text: '  ·  '),
                                    TextSpan(text: '${money(due)} due', style: TextStyle(color: t.danger, fontWeight: FontWeight.w600)),
                                  ],
                                ]),
                                style: context.text.bodyMedium?.copyWith(fontFeatures: tabular),
                              ),
                            ),
                            Group(children: [for (final b in shown) BillRow(bill: b)]),
                          ],
                        ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// One bill in a grouped list.
class BillRow extends StatelessWidget {
  const BillRow({super.key, required this.bill, this.showCustomer = true});
  final Bill bill;
  final bool showCustomer;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final b = bill;
    return InkWell(
      onTap: () => context.push('/bills/${b.id}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(showCustomer ? b.customerName : b.billNo,
                      style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w500, height: 1.3)),
                  const SizedBox(height: 3),
                  Text(
                    [if (showCustomer) b.billNo, relativeDay(b.date)].join('  ·  '),
                    style: context.text.bodyMedium?.copyWith(height: 1.3),
                  ),
                  const SizedBox(height: 6),
                  StatusLabel(b.status),
                ],
              ),
            ),
            const SizedBox(width: Space.md),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(money(b.total), style: context.text.titleMedium?.copyWith(fontFeatures: tabular)),
                const SizedBox(height: 4),
                Text(
                  b.hasDue ? '${money(b.balance)} due' : 'Paid',
                  style: context.text.labelMedium?.copyWith(
                    color: b.hasDue ? t.danger : t.success,
                    fontWeight: FontWeight.w600,
                    fontFeatures: tabular,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
