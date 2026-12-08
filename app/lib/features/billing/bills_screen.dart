import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models/bill.dart';
import '../../data/providers.dart';
import '../../data/repositories/repositories.dart' show kPageSize;
import '../../data/search.dart';
import '../../core/router.dart' show shellScaffoldKey;
import '../../widgets/common.dart';

/// The Bills tab: delivered orders, which are the shop's bills, and whether
/// they're paid. Orders still being made are on the Orders tab.
enum BillFilter {
  all('All'),
  due('Unpaid'),
  paid('Paid');

  const BillFilter(this.label);
  final String label;

  bool test(Bill b) => b.isBilled && switch (this) {
        BillFilter.all => true,
        BillFilter.due => b.hasDue,
        BillFilter.paid => !b.hasDue,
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
  final _debounce = Debouncer();
  final _sticky = StickyValue<List<Bill>>();
  String _query = '';
  int _limit = kPageSize;

  @override
  void didUpdateWidget(covariant BillsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialFilter != widget.initialFilter) _setFilter(widget.initialFilter);
  }

  @override
  void dispose() {
    _debounce.dispose();
    super.dispose();
  }

  void _setFilter(BillFilter f) {
    _filter = f;
    _limit = kPageSize;
    _sticky.reset(); // don't show the previous filter's bills while this one loads
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final searching = searchToken(_query) != null;
    // Each filter reads its own targeted query instead of loading every bill, a
    // page at a time: the unpaid bills, or the newest delivered orders.
    final paged = !searching;
    final bills = _sticky.keep(searching
        ? ref.watch(billSearchProvider(_query))
        : switch (_filter) {
            BillFilter.due => ref.watch(dueBillsProvider(_limit)),
            BillFilter.all || BillFilter.paid => ref.watch(recentBillsProvider((limit: _limit, status: OrderStatus.delivered))),
          });
    // Unpaid comes a page at a time, so its header gives the counted totals of all of them.
    final dueTotals = _filter == BillFilter.due && !searching ? ref.watch(billTotalsProvider).value : null;
    return PageScaffold(
      title: 'Bill Book',
      onMenu: () => shellScaffoldKey.currentState?.openDrawer(),
      // No "New bill" here: every bill starts as an order (Orders tab).
      slivers: [
        PagePad(
          bottom: Space.md,
          child: SearchField(
            hint: 'Name, mobile or bill number',
            onChanged: (v) => _debounce(() => setState(() => _query = v)),
          ),
        ),
        SliverToBoxAdapter(
          child: FilterBar<BillFilter>(
            values: BillFilter.values,
            selected: _filter,
            label: (f) => f.label,
            onSelected: (f) => setState(() => _setFilter(f)),
          ),
        ),
        AsyncSliver(
          value: bills,
          builder: (list) {
            final shown = list.where(_filter.test).toList();
            final shownDue = shown.where((b) => b.hasDue).fold(0.0, (s, b) => s + b.balance);
            final total = shown.fold(0.0, (s, b) => s + b.total);
            final more = paged && list.length >= _limit;
            var count = '${more ? 'Latest ' : ''}${shown.length} bill${shown.length == 1 ? '' : 's'}';
            var due = shownDue;
            final totals = dueTotals;
            if (totals != null) {
              count = '${totals.dueBills} unpaid bill${totals.dueBills == 1 ? '' : 's'}';
              due = totals.pendingDues;
            }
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
                            title: searching
                                ? 'No match'
                                : (list.isEmpty && _filter == BillFilter.all ? 'No bills yet' : 'Nothing here'),
                            message: searching
                                ? 'No bill matches “${_query.trim()}”. Orders not yet delivered are on the Orders tab.'
                                : switch (_filter) {
                                    BillFilter.all => 'An order becomes a bill when it’s delivered.',
                                    BillFilter.due => 'Nothing unpaid: every delivered order is paid for.',
                                    BillFilter.paid => 'No fully paid bills yet.',
                                  },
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
                                  TextSpan(text: dueTotals != null ? count : '$count  ·  ${money(total)}'),
                                  if (due > 0) ...[
                                    const TextSpan(text: '  ·  '),
                                    TextSpan(text: '${money(due)} unpaid', style: TextStyle(color: t.danger, fontWeight: FontWeight.w600)),
                                  ],
                                ]),
                                style: context.text.bodyMedium?.copyWith(fontFeatures: tabular),
                              ),
                            ),
                            Group(children: [for (final b in shown) BillRow(bill: b, showStatus: false)]),
                            if (more) ShowMoreButton(onPressed: () => setState(() => _limit += kPageSize)),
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
  const BillRow({super.key, required this.bill, this.showCustomer = true, this.showStatus = true});
  final Bill bill;
  final bool showCustomer;

  /// The order's status (off on the Bills tab, where every bill is delivered).
  final bool showStatus;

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
                  if (showStatus) ...[
                    const SizedBox(height: 6),
                    StatusLabel(b.status),
                  ],
                ],
              ),
            ),
            const SizedBox(width: Space.md),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(b.priced ? money(b.total) : '—', style: context.text.titleMedium?.copyWith(fontFeatures: tabular)),
                const SizedBox(height: 4),
                Text(
                  !b.priced
                      ? 'No price yet'
                      : (!b.hasDue ? 'Paid' : (b.isBilled ? '${money(b.balance)} due' : '${money(b.balance)} on pick-up')),
                  style: context.text.labelMedium?.copyWith(
                    color: !b.priced ? t.textSecondary : (!b.hasDue ? t.success : (b.isBilled ? t.danger : t.textSecondary)),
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
