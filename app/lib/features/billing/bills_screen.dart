import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models/bill.dart';
import '../../data/providers.dart';
import '../../data/repositories/repositories.dart' show BillTotals, kPageSize;
import '../../data/search.dart';
import '../../widgets/common.dart' show AsyncSliver, Debouncer, StickyValue, StatusLabel;
import '../../widgets/tab_header.dart';
import '../settings/export_data.dart' show exportData;

/// The Bills tab: delivered orders, which are the shop's bills, and whether
/// they're paid. Orders still being made are on the Orders tab.
enum BillFilter {
  all('All'),
  due('Unpaid'),
  paid('Paid');

  const BillFilter(this.label);
  final String label;

  bool test(Bill b) =>
      b.isBilled &&
      switch (this) {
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
    // Home's "Dues" opens this tab on Unpaid.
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
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final searching = searchToken(_query) != null;
    // Each filter reads its own targeted query instead of loading every bill, a
    // page at a time: the unpaid bills, or the newest delivered orders.
    final paged = !searching;
    final bills = _sticky.keep(
      searching
          ? ref.watch(billSearchProvider(_query))
          : switch (_filter) {
              BillFilter.due => ref.watch(dueBillsProvider(_limit)),
              BillFilter.all ||
              BillFilter.paid => ref.watch(recentBillsProvider((limit: _limit, status: OrderStatus.delivered))),
            },
    );
    // Counted by the server (the figures Home uses): the Unpaid count on its
    // segment, and the summary of every unpaid bill, not just the page loaded.
    final totals = ref.watch(billTotalsProvider).value;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.ground,
        // No "New bill" here: every bill starts as an order (Orders tab).
        body: SafeArea(
          bottom: false,
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              const SliverToBoxAdapter(child: TabHeader(title: 'Bill Book')),
              AsyncSliver(
                value: bills,
                loading: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Container(
                    height: 150,
                    decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.hero)),
                  ),
                ),
                builder: (list) {
                  final shown = list.where(_filter.test).toList();
                  final more = paged && list.length >= _limit;
                  return SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                    sliver: SliverToBoxAdapter(
                      child: _Summary(
                        filter: _filter,
                        searching: searching,
                        bills: shown,
                        partial: more,
                        totals: _filter == BillFilter.due && !searching ? totals : null,
                      ),
                    ),
                  );
                },
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    children: [
                      ClaritySearchField(
                        hint: 'Name, mobile or bill number',
                        label: 'Search bills',
                        onChanged: (v) => _debounce(() => setState(() => _query = v)),
                      ),
                      const SizedBox(height: 12),
                      ClaritySegmented<BillFilter>(
                        values: BillFilter.values,
                        selected: _filter,
                        label: (f) => f == BillFilter.due && totals != null && totals.dueBills > 0
                            ? '${f.label} · ${totals.dueBills}'
                            : f.label,
                        onChanged: (f) => setState(() => _setFilter(f)),
                      ),
                    ],
                  ),
                ),
              ),
              AsyncSliver(
                value: bills,
                loading: const SizedBox.shrink(),
                builder: (list) {
                  final shown = list.where(_filter.test).toList();
                  final more = paged && list.length >= _limit;
                  if (shown.isEmpty) {
                    return SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
                      sliver: SliverToBoxAdapter(
                        child: _Empty(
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
                      ),
                    );
                  }
                  // One entry per date heading or bill, so only the rows on screen are built.
                  final sections = _byDate(shown);
                  final entries = <Object>[];
                  var n = 0;
                  for (var i = 0; i < sections.length; i++) {
                    entries.add((label: sections[i].title, top: i == 0 ? 22.0 : 18.0));
                    final bills = sections[i].bills;
                    for (var j = 0; j < bills.length; j++) {
                      entries.add((bill: bills[j], first: j == 0, last: j == bills.length - 1, n: n++));
                    }
                  }
                  if (more) entries.add(#more);
                  return SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverList.builder(
                      itemCount: entries.length,
                      itemBuilder: (_, i) => switch (entries[i]) {
                        (label: final String label, top: final double top) => ClaritySectionLabel(label, top: top),
                        (bill: final Bill b, first: final bool first, last: final bool last, n: final int n) =>
                          FadeSlideIn(
                            key: ValueKey(b.id),
                            index: n,
                            child: ClarityGroupSlice(
                              first: first,
                              last: last,
                              child: _BillLine(bill: b),
                            ),
                          ),
                        _ => Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Center(
                            child: TextButton(
                              onPressed: () => setState(() => _limit += kPageSize),
                              style: TextButton.styleFrom(
                                foregroundColor: c.accentText,
                                textStyle: inter(15, c.accentText, weight: FontWeight.w600),
                              ),
                              child: const Text('Show more'),
                            ),
                          ),
                        ),
                      },
                    ),
                  );
                },
              ),
              // Room to scroll the last row clear of the bottom bar.
              SliverToBoxAdapter(child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The dark card at the top: what the bills shown add up to, what's been
/// received and what's still unpaid, and Export.
class _Summary extends ConsumerWidget {
  const _Summary({
    required this.filter,
    required this.searching,
    required this.bills,
    required this.partial,
    this.totals,
  });
  final BillFilter filter;
  final bool searching;
  final List<Bill> bills;

  /// Only the newest page is loaded, so the figures are for those.
  final bool partial;

  /// Counted totals of every unpaid bill (Unpaid only).
  final BillTotals? totals;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Ink in light mode; in dark mode an ink card would be white, so it's the raised surface.
    final bg = dark ? c.surface : c.ink;
    final fg = dark ? c.ink : c.onInk;
    final muted = dark ? c.secondary : const Color(0xFFB9B9C0);
    final unpaidColor = dark ? c.due : const Color(0xFFFF9A8A);

    final t = totals;
    final count = t?.dueBills ?? bills.length;
    final billed = bills.fold(0.0, (s, b) => s + b.total);
    final received = bills.fold(0.0, (s, b) => s + b.paid);
    final double unpaid = t?.pendingDues ?? bills.fold<double>(0, (s, b) => s + (b.hasDue ? b.balance : 0));
    final unpaidOnly = t != null;
    final title = searching
        ? 'Matching bills'
        : switch (filter) {
            BillFilter.all => partial ? 'Latest ${bills.length} bills' : 'All bills',
            BillFilter.due => 'Still to collect',
            BillFilter.paid => partial ? 'Paid, of the latest bills' : 'Paid bills',
          };

    Widget figure(String value, String label, {Color? color}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: inter(16, color ?? fg, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
        ),
        Text(label, style: inter(13, muted)),
      ],
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(22, 18, 18, 20),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(CRadius.hero)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title, style: inter(14, muted, weight: FontWeight.w500)),
              ),
              TextButton(
                onPressed: () => exportData(context, ref),
                style: TextButton.styleFrom(
                  backgroundColor: fg.withValues(alpha: 0.14),
                  foregroundColor: fg,
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: const StadiumBorder(),
                  textStyle: inter(13, fg, weight: FontWeight.w600),
                ),
                child: const Text('Export', semanticsLabel: 'Export the shop’s data to Excel'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: AnimatedNumber(
              value: unpaidOnly ? unpaid : billed,
              format: money,
              style: inter(
                40,
                unpaidOnly && unpaid > 0 ? unpaidColor : fg,
                weight: FontWeight.w600,
                spacing: -1.4,
                height: 1.15,
              ).copyWith(fontFeatures: clarityTabular),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 22,
            runSpacing: 8,
            children: [
              figure('$count', count == 1 ? 'Bill' : 'Bills'),
              if (!unpaidOnly) figure(money(received), 'Received'),
              if (!unpaidOnly || unpaid == 0) figure(money(unpaid), 'Unpaid', color: unpaid > 0 ? unpaidColor : null),
            ],
          ),
        ],
      ),
    );
  }
}

/// One bill: who, its number and date, how it was paid; the amount and whether
/// anything is left.
class _BillLine extends StatelessWidget {
  const _BillLine({required this.bill});
  final Bill bill;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final b = bill;
    final now = DateTime.now();
    final today = b.date.year == now.year && b.date.month == now.month && b.date.day == now.day;
    final modes = <String>{for (final p in b.payments) p.mode.label};
    final details = [
      b.billNo,
      today ? DateFormat('h:mm a').format(b.date) : DateFormat('d MMM').format(b.date),
      if (modes.isNotEmpty) modes.join(' + '),
    ].join(' · ');
    final (state, stateColor) = !b.priced
        ? ('No price yet', c.secondary)
        : (!b.hasDue ? ('Paid', c.paid) : ('${money(b.balance)} due', c.due));
    return Semantics(
      button: true,
      label: '${b.customerName}, bill $details, ${b.priced ? money(b.total) : 'no price'}, $state',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => context.push('/bills/${b.id}'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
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
                    const SizedBox(height: 1),
                    Text(details, style: inter(14, c.secondary), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    b.priced ? money(b.total) : '—',
                    style: inter(16, c.ink, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    state,
                    style: inter(13, stateColor, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Newest first, under Today, Yesterday, Past week, Earlier this month, then
/// one heading per month.
List<({String title, List<Bill> bills})> _byDate(List<Bill> bills) {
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

  final out = <({String title, List<Bill> bills})>[];
  for (final b in bills) {
    final title = titleOf(b.date);
    if (out.isEmpty || out.last.title != title) out.add((title: title, bills: []));
    out.last.bills.add(b);
  }
  return out;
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
                  Text(
                    showCustomer ? b.customerName : b.billNo,
                    style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w500, height: 1.3),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    [if (showCustomer) b.billNo, relativeDay(b.date)].join('  ·  '),
                    style: context.text.bodyMedium?.copyWith(height: 1.3),
                  ),
                  if (showStatus) ...[const SizedBox(height: 6), StatusLabel(b.status)],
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
                      : (!b.hasDue
                            ? 'Paid'
                            : (b.isBilled ? '${money(b.balance)} due' : '${money(b.balance)} on pick-up')),
                  style: context.text.labelMedium?.copyWith(
                    color: !b.priced
                        ? t.textSecondary
                        : (!b.hasDue ? t.success : (b.isBilled ? t.danger : t.textSecondary)),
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
