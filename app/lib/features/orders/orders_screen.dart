import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/router.dart' show shellScaffoldKey;
import '../../core/theme.dart';
import '../../data/models/bill.dart';
import '../../data/providers.dart';
import '../../data/repositories/repositories.dart' show kPageSize;
import '../../data/search.dart';
import '../../widgets/common.dart';
import '../../widgets/view_toggle.dart';

// The Orders tab: what customers have ordered (spectacles, lenses…), tracked
// from Ordered through In lab and Ready to Delivered. An order is stored as a
// bill: the same record carries the items, the advance and later payments, and
// is what gets printed or shared as the bill.

/// Key under which this page's grid / list choice is saved.
const _kPage = 'orders';

enum OrderFilter {
  active('Active'),
  inProgress('In progress'),
  ready('Ready'),
  delivered('Delivered'),
  all('All');

  const OrderFilter(this.label);
  final String label;

  bool test(Bill b) => switch (this) {
    OrderFilter.active => b.isOpenOrder,
    OrderFilter.inProgress => b.status == OrderStatus.ordered || b.status == OrderStatus.inLab,
    OrderFilter.ready => b.status == OrderStatus.ready,
    OrderFilter.delivered => b.status == OrderStatus.delivered,
    OrderFilter.all => true,
  };

  /// Still being worked on or waiting: sorted by when they're due, not when ordered.
  bool get byDueDate => this == active || this == inProgress || this == ready;
}

/// When an open order is due: "Late by 2 days", "Due today", "Due Fri 12 Dec".
/// A ready order is the customer's to collect, so it's never "late": it reads
/// "Pick-up Fri 12 Dec", or "Waiting since 24 Nov" once that day has passed.
/// Null once it's delivered.
({String text, bool late, bool today})? orderDue(Bill b, {DateTime? now}) {
  if (b.status == OrderStatus.delivered) return null;
  final d = b.deliveryDate;
  if (d == null) return (text: 'No delivery date', late: false, today: false);
  final n = now ?? DateTime.now();
  final days = DateTime(d.year, d.month, d.day).difference(DateTime(n.year, n.month, n.day)).inDays;
  if (b.status == OrderStatus.ready) {
    final text = days < 0
        ? 'Waiting since ${DateFormat('d MMM').format(d)}'
        : days == 0
        ? 'Pick-up today'
        : 'Pick-up ${DateFormat(days < 7 ? 'EEE d MMM' : 'd MMM').format(d)}';
    return (text: text, late: false, today: false);
  }
  if (days < 0) return (text: 'Late by ${-days} day${days == -1 ? '' : 's'}', late: true, today: false);
  if (days == 0) return (text: 'Due today', late: false, today: true);
  if (days == 1) return (text: 'Due tomorrow', late: false, today: false);
  return (text: 'Due ${DateFormat(days < 7 ? 'EEE d MMM' : 'd MMM').format(d)}', late: false, today: false);
}

/// "Frame · Progressive lens", what the order is for.
String orderItems(Bill b) {
  final names = <String>[];
  for (final i in b.items) {
    if (!names.contains(i.name)) names.add(i.name);
  }
  return names.isEmpty ? 'No items' : names.join('  ·  ');
}

/// A run of orders under one heading, e.g. "Late · 2".
typedef _Section = ({String title, List<Bill> orders});

class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key, this.initialFilter = OrderFilter.active});
  final OrderFilter initialFilter;

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  late OrderFilter _filter = widget.initialFilter;
  final _debounce = Debouncer();
  final _sticky = StickyValue<List<Bill>>();
  final _scroll = ScrollController();
  String _query = '';
  int _limit = kPageSize;

  @override
  void didUpdateWidget(covariant OrdersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Home's "Ready for pick-up" and "In progress" open this tab on a filter.
    if (oldWidget.initialFilter != widget.initialFilter) _setFilter(widget.initialFilter);
  }

  @override
  void dispose() {
    _debounce.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _setFilter(OrderFilter f) {
    _filter = f;
    _limit = kPageSize;
    _sticky.reset(); // don't show the previous filter's orders while this one loads
  }

  @override
  Widget build(BuildContext context) {
    final searching = searchToken(_query) != null;
    // Open orders come whole (they stay short); delivered and all are paged.
    final paged = !searching && !_filter.byDueDate;
    final orders = _sticky.keep(
      searching
          ? ref.watch(billSearchProvider(_query))
          : switch (_filter) {
              OrderFilter.active || OrderFilter.inProgress || OrderFilter.ready => ref.watch(openOrdersProvider),
              OrderFilter.delivered => ref.watch(recentBillsProvider((limit: _limit, status: OrderStatus.delivered))),
              OrderFilter.all => ref.watch(recentBillsProvider((limit: _limit, status: null))),
            },
    );
    final grid = ref.watch(viewLayoutProvider(_kPage)) == ViewLayout.grid;
    ref.listen(viewLayoutProvider(_kPage), (_, _) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });

    return PageScaffold(
      title: 'Orders',
      onMenu: () => shellScaffoldKey.currentState?.openDrawer(),
      controller: _scroll,
      fab: FloatingActionButton.extended(
        heroTag: 'orders-fab',
        onPressed: () => context.push('/bills/new'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New order'),
      ),
      slivers: [
        PagePad(
          child: SearchField(
            hint: 'Name, mobile or order number',
            onChanged: (v) => _debounce(() => setState(() => _query = v)),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.only(top: Space.md),
          sliver: SliverToBoxAdapter(
            child: FilterBar<OrderFilter>(
              values: OrderFilter.values,
              selected: _filter,
              label: (f) => f.label,
              onSelected: (f) => setState(() => _setFilter(f)),
            ),
          ),
        ),
        AsyncSliver(
          value: orders,
          builder: (list) {
            final shown = list.where(_filter.test).toList();
            if (shown.isEmpty) {
              return SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.assignment_outlined,
                  title: searching ? 'No match' : (list.isEmpty && _filter == OrderFilter.all ? 'No orders yet' : 'Nothing here'),
                  message: searching
                      ? 'No order matches “${_query.trim()}”. Try a name, mobile number or order number.'
                      : switch (_filter) {
                          OrderFilter.active || OrderFilter.inProgress => 'No orders waiting. Tap “New order” when a customer orders.',
                          OrderFilter.ready => 'No orders waiting for pick-up.',
                          OrderFilter.delivered => 'Delivered orders will appear here.',
                          OrderFilter.all => 'Tap “New order” when a customer orders spectacles or lenses.',
                        },
                ),
              );
            }
            final more = paged && list.length >= _limit;
            final sections = !searching && _filter.byDueDate ? _byDue(shown) : _byOrderDate(shown);
            final perRow = _columns(context);
            // A heading, then its orders: a row of cards at a time (grid), or
            // one card per order (list).
            final items = <Object>[];
            var index = 0;
            for (final s in sections) {
              items.add(s);
              if (grid) {
                for (var i = 0; i < s.orders.length; i += perRow) {
                  items.add((row: s.orders.sublist(i, (i + perRow).clamp(0, s.orders.length)), first: index + i));
                }
              } else {
                for (var i = 0; i < s.orders.length; i++) {
                  items.add((order: s.orders[i], first: index + i));
                }
              }
              index += s.orders.length;
            }
            return SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: Space.page),
              sliver: SliverList.builder(
                itemCount: items.length + (more ? 1 : 0),
                itemBuilder: (_, i) {
                  if (i == items.length) return ShowMoreButton(onPressed: () => setState(() => _limit += kPageSize));
                  return switch (items[i]) {
                    // The first heading also carries the grid / list switch,
                    // right under the filter chips, as on Prescriptions.
                    final _Section s => SectionLabel(
                      '${s.title} · ${s.orders.length}',
                      top: i == 0 ? Space.xs : Space.xl - Space.md,
                      trailing: i == 0 ? const ViewToggleButton(page: _kPage) : null,
                    ),
                    (row: final List<Bill> row, first: final int first) => Padding(
                      padding: const EdgeInsets.only(bottom: Space.md),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var c = 0; c < perRow; c++) ...[
                              if (c > 0) const SizedBox(width: Space.md),
                              Expanded(
                                child: c < row.length
                                    ? FadeSlideIn(key: ValueKey(row[c].id), index: first + c, child: OrderCard(order: row[c]))
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    (order: final Bill o, first: final int first) => Padding(
                      padding: const EdgeInsets.only(bottom: Space.sm),
                      child: FadeSlideIn(key: ValueKey('list-${o.id}'), index: first, child: OrderRow(order: o)),
                    ),
                    _ => const SizedBox.shrink(),
                  };
                },
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Two cards a row on a phone; fewer with large system text, more on tablets
/// and in landscape.
int _columns(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width - 2 * Space.page;
  final minCard = 2 * Space.md + MediaQuery.textScalerOf(context).scale(120);
  return ((width + Space.md) / (minCard + Space.md)).floor().clamp(1, 4);
}

/// Open orders by what needs doing first: ready to hand over, then late, then
/// by how soon they're due.
List<_Section> _byDue(List<Bill> orders) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  int daysLeft(Bill b) {
    final d = b.deliveryDate!;
    return DateTime(d.year, d.month, d.day).difference(today).inDays;
  }

  String titleOf(Bill b) {
    if (b.status == OrderStatus.ready) return 'Ready for pick-up';
    if (b.deliveryDate == null) return 'No delivery date';
    final left = daysLeft(b);
    if (left < 0) return 'Late';
    if (left == 0) return 'Due today';
    if (left == 1) return 'Due tomorrow';
    if (left < 7) return 'Due this week';
    return 'Due later';
  }

  const order = ['Ready for pick-up', 'Late', 'Due today', 'Due tomorrow', 'Due this week', 'Due later', 'No delivery date'];
  final sorted = [...orders]..sort((a, b) {
      final da = a.deliveryDate, db = b.deliveryDate;
      if (da == null || db == null) return da == null ? (db == null ? b.date.compareTo(a.date) : 1) : -1;
      return da != db ? da.compareTo(db) : a.date.compareTo(b.date);
    });
  final groups = <String, List<Bill>>{};
  for (final b in sorted) {
    (groups[titleOf(b)] ??= []).add(b);
  }
  return [
    for (final t in order)
      if (groups[t] case final list?) (title: t, orders: list),
  ];
}

/// Newest first, under day headings: Today, Yesterday, Past week, Earlier
/// this month, then one per month.
List<_Section> _byOrderDate(List<Bill> orders) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  String titleOf(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    final ago = today.difference(d).inDays;
    if (ago == 0) return 'Today';
    if (ago == 1) return 'Yesterday';
    if (ago > 1 && ago < 7) return 'Past week';
    if (d.year == today.year && d.month == today.month) return 'Earlier this month';
    return DateFormat(d.year == today.year ? 'MMMM' : 'MMMM yyyy').format(d);
  }

  final out = <_Section>[];
  for (final b in orders) {
    final title = titleOf(b.date);
    if (out.isEmpty || out.last.title != title) out.add((title: title, orders: []));
    out.last.orders.add(b);
  }
  return out;
}

/// One sentence for screen readers instead of a card's fragments.
String _spoken(Bill b) => [
  '${b.customerName}, order ${b.billNo}',
  orderItems(b),
  b.status.label,
  ?orderDue(b)?.text,
  !b.priced
      ? 'no price yet'
      : (!b.hasDue ? 'paid' : (b.isBilled ? '${money(b.balance)} due' : '${money(b.balance)} to pay on pick-up')),
].join('. ');

/// When it's due, in red when late and amber when due today.
class _DueLine extends StatelessWidget {
  const _DueLine(this.order);
  final Bill order;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final due = orderDue(order);
    final color = due == null ? t.textSecondary : (due.late ? t.danger : (due.today ? t.warning : t.textSecondary));
    return Row(
      children: [
        Icon(due == null ? Icons.check_circle_outline_rounded : Icons.event_outlined, size: 15, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            due?.text ?? 'Ordered ${relativeDay(order.date).toLowerCase()}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.bodySmall?.copyWith(
              color: color,
              fontWeight: due != null && (due.late || due.today) ? FontWeight.w600 : null,
            ),
          ),
        ),
      ],
    );
  }
}

class _Balance extends StatelessWidget {
  const _Balance(this.order);
  final Bill order;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // Before delivery a balance is paid at pick-up; only after it is it owed.
    final o = order;
    return Text(
      !o.priced
          ? 'No price yet'
          : (!o.hasDue ? 'Paid' : (o.isBilled ? '${money(o.balance)} due' : '${money(o.balance)} on pick-up')),
      maxLines: 1,
      style: context.text.labelMedium?.copyWith(
        color: !o.priced ? t.textSecondary : (!o.hasDue ? t.success : (o.isBilled ? t.danger : t.textSecondary)),
        fontWeight: FontWeight.w600,
        fontFeatures: tabular,
      ),
    );
  }
}

BoxDecoration _cardDecoration(BuildContext context) {
  final t = context.tokens;
  return BoxDecoration(
    color: t.surface,
    borderRadius: BorderRadius.circular(Radii.lg),
    border: Border.all(color: t.border),
  );
}

/// One order as a card in the grid: who, what, when it's due, where it is.
class OrderCard extends StatelessWidget {
  const OrderCard({super.key, required this.order});
  final Bill order;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final o = order;
    return Container(
      decoration: _cardDecoration(context),
      child: Pressable(
        onTap: () => context.push('/bills/${o.id}'),
        semanticLabel: _spoken(o),
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.all(Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(o.customerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                const SizedBox(height: 2),
                Text(o.billNo, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                const SizedBox(height: Space.md),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
                  decoration: BoxDecoration(color: t.surfaceMuted, borderRadius: BorderRadius.circular(Radii.md)),
                  child: Text(
                    orderItems(o),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodyMedium?.copyWith(color: t.text, height: 1.35),
                  ),
                ),
                const Spacer(),
                const SizedBox(height: Space.sm),
                _DueLine(o),
                const SizedBox(height: Space.sm),
                StatusLabel(o.status),
                const SizedBox(height: 2),
                _Balance(o),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One order as a compact card, for the list view.
class OrderRow extends StatelessWidget {
  const OrderRow({super.key, required this.order});
  final Bill order;

  @override
  Widget build(BuildContext context) {
    final o = order;
    return Container(
      decoration: _cardDecoration(context),
      child: Pressable(
        onTap: () => context.push('/bills/${o.id}'),
        semanticLabel: _spoken(o),
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(o.customerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        '${o.billNo}  ·  ${orderItems(o)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodyMedium,
                      ),
                      const SizedBox(height: Space.xs),
                      _DueLine(o),
                    ],
                  ),
                ),
                const SizedBox(width: Space.md),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    StatusLabel(o.status),
                    const SizedBox(height: Space.sm),
                    _Balance(o),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
