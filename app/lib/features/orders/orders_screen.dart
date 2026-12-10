import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/format.dart';
import '../../core/motion.dart';
import '../../data/models/bill.dart';
import '../../data/providers.dart';
import '../../data/repositories/repositories.dart' show kPageSize;
import '../../data/search.dart';
import '../../widgets/common.dart' show AsyncSliver, Debouncer, StickyValue;
import '../../widgets/tab_header.dart';
import '../../widgets/view_toggle.dart';
import '../billing/bill_detail_screen.dart' show sendReadyMessage;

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

/// Page margin, and the gap between grid cards.
const _pad = 20.0;
const _gap = 12.0;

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
    // Home's "Ready to collect" and "In progress" open this tab on a filter.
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
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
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
    // The chips' counts come from the server's counts Home already uses: no extra reads.
    final totals = ref.watch(billTotalsProvider).value;
    String chipLabel(OrderFilter f) {
      final n = totals == null
          ? null
          : switch (f) {
              OrderFilter.active => totals.readyOrders + totals.inProgressOrders,
              OrderFilter.inProgress => totals.inProgressOrders,
              OrderFilter.ready => totals.readyOrders,
              OrderFilter.delivered || OrderFilter.all => null,
            };
      return n == null ? f.label : '${f.label} · $n';
    }

    final grid = ref.watch(viewLayoutProvider(_kPage)) == ViewLayout.grid;
    ref.listen(viewLayoutProvider(_kPage), (_, _) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });

    // The page runs on under the shell's floating bottom bar: lift the round
    // + by the bar's height (see Home).
    final mq = MediaQuery.of(context);
    final barInset = (mq.padding.bottom - mq.viewPadding.bottom).clamp(0.0, double.infinity);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.ground,
        floatingActionButton: Padding(
          padding: EdgeInsets.only(bottom: barInset, right: 4),
          child: const NewOrderButton(),
        ),
        body: SafeArea(
          bottom: false,
          child: CustomScrollView(
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              const SliverToBoxAdapter(
                child: TabHeader(title: 'Orders', actions: [_LayoutToggle()]),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(_pad, 14, _pad, 0),
                sliver: SliverToBoxAdapter(
                  child: ClaritySearchField(
                    hint: 'Name, mobile or order number',
                    label: 'Search orders',
                    onChanged: (v) => _debounce(() => setState(() => _query = v)),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.only(top: 12),
                sliver: SliverToBoxAdapter(
                  child: _FilterChips(
                    selected: _filter,
                    label: chipLabel,
                    onSelected: (f) => setState(() => _setFilter(f)),
                  ),
                ),
              ),
              AsyncSliver(
                value: orders,
                loading: Padding(
                  padding: const EdgeInsets.fromLTRB(_pad, 54, _pad, 0),
                  child: Container(
                    height: 150,
                    decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
                  ),
                ),
                builder: (list) {
                  final shown = list.where(_filter.test).toList();
                  if (shown.isEmpty) {
                    return SliverPadding(
                      padding: const EdgeInsets.fromLTRB(_pad, 22, _pad, 0),
                      sliver: SliverToBoxAdapter(
                        child: _Empty(
                          title: searching
                              ? 'No match'
                              : (list.isEmpty && _filter == OrderFilter.all ? 'No orders yet' : 'Nothing here'),
                          message: searching
                              ? 'No order matches “${_query.trim()}”. Try a name, mobile number or order number.'
                              : switch (_filter) {
                                  OrderFilter.active ||
                                  OrderFilter.inProgress => 'No orders waiting. Tap + when a customer orders.',
                                  OrderFilter.ready => 'No orders waiting for pick-up.',
                                  OrderFilter.delivered => 'Delivered orders will appear here.',
                                  OrderFilter.all => 'Tap + when a customer orders spectacles or lenses.',
                                },
                        ),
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
                    padding: const EdgeInsets.symmetric(horizontal: _pad),
                    sliver: SliverList.builder(
                      itemCount: items.length + (more ? 1 : 0),
                      itemBuilder: (_, i) {
                        if (i == items.length) {
                          return Center(
                            child: TextButton(
                              onPressed: () => setState(() => _limit += kPageSize),
                              style: TextButton.styleFrom(
                                foregroundColor: c.accentText,
                                textStyle: inter(15, c.accentText, weight: FontWeight.w600),
                              ),
                              child: const Text('Show more'),
                            ),
                          );
                        }
                        return switch (items[i]) {
                          final _Section s => ClaritySectionLabel(
                            s.title,
                            top: i == 0 ? 22 : 12,
                            color: s.title == 'Ready for pick-up' ? c.waiting : null,
                          ),
                          (row: final List<Bill> row, first: final int first) => Padding(
                            padding: const EdgeInsets.only(bottom: _gap),
                            child: IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (var col = 0; col < perRow; col++) ...[
                                    if (col > 0) const SizedBox(width: _gap),
                                    Expanded(
                                      child: col < row.length
                                          ? FadeSlideIn(
                                              key: ValueKey(row[col].id),
                                              index: first + col,
                                              child: OrderCard(order: row[col]),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          (order: final Bill o, first: final int first) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: FadeSlideIn(
                              key: ValueKey('list-${o.id}'),
                              index: first,
                              child: OrderRow(order: o),
                            ),
                          ),
                          _ => const SizedBox.shrink(),
                        };
                      },
                    ),
                  );
                },
              ),
              // Room to scroll the last card clear of the round + and the bottom bar.
              SliverToBoxAdapter(child: SizedBox(height: 104 + mq.padding.bottom)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Switches between cards in a grid and one card per row. Shows the layout
/// you would switch *to*, as in Drive or Files.
class _LayoutToggle extends ConsumerWidget {
  const _LayoutToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    final grid = ref.watch(viewLayoutProvider(_kPage)) == ViewLayout.grid;
    return IconButton(
      tooltip: grid ? 'List view' : 'Grid view',
      onPressed: () {
        Motion.tick();
        ref.read(viewLayoutProvider(_kPage).notifier).toggle();
      },
      style: IconButton.styleFrom(
        backgroundColor: c.surface,
        fixedSize: const Size.square(40),
        minimumSize: const Size.square(40),
      ),
      icon: AnimatedSwitcher(
        duration: Motion.reduced(context) ? Duration.zero : Motion.fast,
        transitionBuilder: (child, a) => FadeTransition(
          opacity: a,
          child: ScaleTransition(scale: a, child: child),
        ),
        child: Icon(
          grid ? Icons.view_agenda_outlined : Icons.grid_view_rounded,
          key: ValueKey(grid),
          size: 20,
          color: c.ink,
        ),
      ),
    );
  }
}

/// Active · 3, In progress · 2, Ready · 1, Delivered, All: one at a time.
class _FilterChips extends StatelessWidget {
  const _FilterChips({required this.selected, required this.label, required this.onSelected});
  final OrderFilter selected;
  final String Function(OrderFilter) label;
  final ValueChanged<OrderFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: _pad),
        itemCount: OrderFilter.values.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final f = OrderFilter.values[i];
          final on = f == selected;
          return Semantics(
            button: true,
            selected: on,
            child: Material(
              color: on ? c.ink : c.surface,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  if (!on) Motion.tick();
                  onSelected(f);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Center(
                    child: Text(
                      label(f),
                      style: inter(
                        14,
                        on ? c.onInk : c.ink,
                        weight: on ? FontWeight.w600 : FontWeight.w500,
                      ).copyWith(fontFeatures: clarityTabular),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.title, required this.message});
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
      child: Column(
        children: [
          Text(title, style: inter(16, c.ink, weight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(message, style: inter(14, c.secondary, height: 1.35), textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

/// Two cards a row on a phone; fewer with large system text, more on tablets
/// and in landscape.
int _columns(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width - 2 * _pad;
  final minCard = 2 * 14 + MediaQuery.textScalerOf(context).scale(120);
  return ((width + _gap) / (minCard + _gap)).floor().clamp(1, 4);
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

  const order = [
    'Ready for pick-up',
    'Late',
    'Due today',
    'Due tomorrow',
    'Due this week',
    'Due later',
    'No delivery date',
  ];
  final sorted = [...orders]
    ..sort((a, b) {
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

/// The colour of each step: grey ordered, blue at the lab, amber ready, green delivered.
Color _statusColor(Clarity c, OrderStatus s) => switch (s) {
  OrderStatus.ordered => c.secondary,
  OrderStatus.inLab => c.accentText,
  OrderStatus.ready => c.waiting,
  OrderStatus.delivered => c.paid,
};

/// "Ready · Pick-up today", "In lab · Due tomorrow", "Delivered · Today". In red
/// when late, amber when due today.
({String text, Color color}) _statusLine(Clarity c, Bill o) {
  final due = orderDue(o);
  final base = _statusColor(c, o.status);
  if (due == null) return (text: '${o.status.label} · ${relativeDay(o.date)}', color: base);
  return (text: '${o.status.label} · ${due.text}', color: due.late ? c.due : (due.today ? c.waiting : base));
}

/// Paid, "₹1,800 on pick-up" before delivery, "₹1,800 due" after it.
({String text, Color color, FontWeight weight}) _balance(Clarity c, Bill o) {
  if (!o.priced) return (text: 'No price yet', color: c.secondary, weight: FontWeight.w400);
  if (!o.hasDue) return (text: 'Paid', color: c.paid, weight: FontWeight.w600);
  if (o.isBilled) return (text: '${money(o.balance)} due', color: c.due, weight: FontWeight.w600);
  return (text: '${money(o.balance)} on pick-up', color: c.secondary, weight: FontWeight.w400);
}

/// Four short bars, one per step from Ordered to Delivered, filled up to this
/// order's step in its colour.
class _Progress extends StatelessWidget {
  const _Progress(this.status);
  final OrderStatus status;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final done = status.index + 1;
    final color = _statusColor(c, status);
    return Row(
      children: [
        for (var i = 0; i < OrderStatus.values.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: AnimatedContainer(
              duration: Motion.medium,
              height: 4,
              decoration: BoxDecoration(color: i < done ? color : c.track, borderRadius: BorderRadius.circular(2)),
            ),
          ),
        ],
      ],
    );
  }
}

/// "Send “ready”": the WhatsApp message, right from the card of a ready order.
class _SendReady extends ConsumerWidget {
  const _SendReady(this.order);
  final Bill order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    return TextButton(
      onPressed: () => sendReadyMessage(context, ref, order),
      style: TextButton.styleFrom(
        foregroundColor: c.accentText,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(0, 36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: inter(14, c.accentText, weight: FontWeight.w600),
      ),
      child: Text('Send “ready”', semanticsLabel: 'Send ${order.customerName} a ready message on WhatsApp'),
    );
  }
}

bool _canSendReady(Bill o) => o.status == OrderStatus.ready && o.customerMobile.trim().isNotEmpty;

/// One order as a card in the grid: who, what, where it is, what's left to pay.
class OrderCard extends StatelessWidget {
  const OrderCard({super.key, required this.order});
  final Bill order;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final o = order;
    final line = _statusLine(c, o);
    final bal = _balance(c, o);
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(CRadius.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/bills/${o.id}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                label: _spoken(o),
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      o.customerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: inter(16, c.ink, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      o.priced ? '${o.billNo} · ${money(o.total)}' : o.billNo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: inter(13, c.secondary).copyWith(fontFeatures: clarityTabular),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(10)),
                      child: Text(
                        orderItems(o),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: inter(14, c.ink, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              const SizedBox(height: 12),
              ExcludeSemantics(child: _Progress(o.status)),
              const SizedBox(height: 8),
              ExcludeSemantics(
                child: Text(
                  line.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: inter(13, line.color, weight: FontWeight.w600, height: 1.3),
                ),
              ),
              const SizedBox(height: 2),
              ExcludeSemantics(
                child: Text(
                  bal.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: inter(13, bal.color, weight: bal.weight).copyWith(fontFeatures: clarityTabular),
                ),
              ),
              if (_canSendReady(o))
                Align(
                  alignment: Alignment.centerLeft,
                  child: Transform.translate(offset: const Offset(-8, 0), child: _SendReady(o)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One order as a wide card, for the list view.
class OrderRow extends StatelessWidget {
  const OrderRow({super.key, required this.order});
  final Bill order;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final o = order;
    final line = _statusLine(c, o);
    final bal = _balance(c, o);
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(CRadius.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/bills/${o.id}'),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, _canSendReady(o) ? 6 : 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                label: _spoken(o),
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Expanded(
                          child: Text(
                            o.customerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: inter(17, c.ink, weight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          o.priced ? money(o.total) : '—',
                          style: inter(17, c.ink, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${o.billNo} · ${orderItems(o)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: inter(14, c.secondary),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          bal.text,
                          style: inter(14, bal.color, weight: bal.weight).copyWith(fontFeatures: clarityTabular),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _Progress(o.status),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ExcludeSemantics(
                      child: Text(
                        line.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: inter(13, line.color, weight: FontWeight.w600),
                      ),
                    ),
                  ),
                  if (_canSendReady(o)) _SendReady(o),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
