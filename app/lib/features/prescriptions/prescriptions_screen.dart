import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/optics.dart';
import '../../data/models/prescription.dart';
import '../../data/providers.dart';
import '../../data/repositories/repositories.dart' show kPageSize;
import '../../data/search.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart' show AsyncSliver, Debouncer, StickyValue;
import '../../widgets/tab_header.dart' show RoundAddButton;
import '../../widgets/photos.dart';
import '../../widgets/view_toggle.dart';

/// Key under which this page's grid / list choice is saved.
const _kPage = 'prescriptions';

class PrescriptionsScreen extends ConsumerStatefulWidget {
  const PrescriptionsScreen({super.key});

  @override
  ConsumerState<PrescriptionsScreen> createState() => _PrescriptionsScreenState();
}

/// Quick date filters shown as chips above the list.
enum _When {
  all('All'),
  today('Today'),
  week('Last 7 days'),
  month('This month'),
  custom('Choose dates…');

  const _When(this.label);
  final String label;
}

/// A run of prescriptions under one day heading, e.g. "Yesterday · 5".
typedef _Section = ({String title, bool datedByTitle, List<Prescription> rxs});

class _PrescriptionsScreenState extends ConsumerState<PrescriptionsScreen> {
  final _debounce = Debouncer();
  final _sticky = StickyValue<List<Prescription>>();
  final _scroll = ScrollController();
  String _query = '';
  _When _when = _When.all;
  DateTimeRange? _range;
  int _limit = kPageSize;

  @override
  void dispose() {
    _debounce.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _setRange(_When when, DateTimeRange? r) {
    _when = when;
    _range = r;
    _limit = kPageSize;
    _sticky.reset();
  }

  bool _inRange(Prescription rx) {
    if (_range == null) return true;
    final d = DateTime(rx.date.year, rx.date.month, rx.date.day);
    return !d.isBefore(_range!.start) && !d.isAfter(_range!.end);
  }

  Future<void> _choose(_When when) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final DateTimeRange? range;
    switch (when) {
      case _When.all:
        range = null;
      case _When.today:
        range = DateTimeRange(start: today, end: today);
      case _When.week:
        range = DateTimeRange(start: today.subtract(const Duration(days: 6)), end: today);
      case _When.month:
        range = DateTimeRange(start: DateTime(today.year, today.month), end: today);
      case _When.custom:
        range = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2015),
          lastDate: today,
          initialDateRange: _when == _When.custom ? _range : null,
        );
        if (range == null) return; // Cancelled: keep the current filter.
    }
    if (mounted) setState(() => _setRange(when, range));
  }

  String _chipLabel(_When w) {
    if (w != _When.custom || _when != _When.custom || _range == null) return w.label;
    final r = _range!;
    final sameDay = r.start == r.end;
    return sameDay ? formatShortDate(r.start) : '${formatShortDate(r.start)} – ${formatShortDate(r.end)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final searching = searchToken(_query) != null;
    // A search looks through every prescription (then the date range applies);
    // otherwise one page of the newest, from the server, within the range.
    final rxs = _sticky.keep(
      searching
          ? ref.watch(prescriptionSearchProvider(_query))
          : ref.watch(recentPrescriptionsProvider((limit: _limit, from: _range?.start, to: _range?.end))),
    );
    final grid = ref.watch(viewLayoutProvider(_kPage)) == ViewLayout.grid;
    // Grid cards and list rows differ in height, so the same scroll offset
    // would land on unrelated records: start the new layout from the top.
    ref.listen(viewLayoutProvider(_kPage), (_, _) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.ground,
        floatingActionButton: RoundAddButton(label: 'New Rx', onTap: () => context.push('/prescriptions/new')),
        body: SafeArea(
          bottom: false,
          child: CustomScrollView(
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 20, 0),
                  child: SizedBox(
                    height: 48,
                    child: Row(
                      children: [
                        if (ModalRoute.of(context)?.impliesAppBarDismissal ?? false) const ClarityBackButton(),
                        const Spacer(),
                        const _LayoutToggle(),
                      ],
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
                sliver: SliverToBoxAdapter(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Prescriptions',
                      style: inter(32, c.ink, weight: FontWeight.w700, spacing: -1, height: 1.15),
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                sliver: SliverToBoxAdapter(
                  child: ClaritySearchField(
                    hint: 'Name, mobile or RX number',
                    label: 'Search prescriptions',
                    onChanged: (v) => _debounce(() => setState(() => _query = v)),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.only(top: 12),
                sliver: SliverToBoxAdapter(
                  child: _DateChips(selected: _when, label: _chipLabel, onSelected: _choose),
                ),
              ),
              AsyncSliver(
                value: rxs,
                loading: const Padding(padding: EdgeInsets.fromLTRB(20, 54, 20, 0), child: _Placeholder()),
                builder: (list) {
                  final shown = list.where(_inRange).toList();
                  final filtered = searching || _range != null;
                  if (shown.isEmpty) {
                    return SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
                      sliver: SliverToBoxAdapter(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
                          decoration: BoxDecoration(
                            color: c.surface,
                            borderRadius: BorderRadius.circular(CRadius.card),
                          ),
                          child: Column(
                            children: [
                              Text(
                                filtered ? 'Nothing found' : 'No prescriptions yet',
                                style: inter(16, c.ink, weight: FontWeight.w600),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                filtered ? 'Try another name or date range.' : 'Record a customer’s eye power with +.',
                                textAlign: TextAlign.center,
                                style: inter(14, c.secondary, height: 1.35),
                              ),
                              if (_range != null) ...[
                                const SizedBox(height: 10),
                                TopBarButton(
                                  label: 'Show all dates',
                                  bold: true,
                                  onPressed: () => setState(() => _setRange(_When.all, null)),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  }
                  final more = !searching && list.length >= _limit;
                  final perRow = _columns(context);
                  // Flatten into what the list scrolls through: a heading, then that
                  // day's cards a row at a time (grid), or its rows (list).
                  final items = <Object>[];
                  var index = 0;
                  for (final s in _sections(shown)) {
                    items.add(s);
                    if (!grid) {
                      items.add((panel: s.rxs, first: index, dated: !s.datedByTitle));
                    } else {
                      for (var i = 0; i < s.rxs.length; i += perRow) {
                        items.add((
                          rxs: s.rxs.sublist(i, (i + perRow).clamp(0, s.rxs.length)),
                          first: index + i,
                          dated: !s.datedByTitle,
                        ));
                      }
                    }
                    index += s.rxs.length;
                  }
                  return SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverList.builder(
                      itemCount: items.length + (more ? 1 : 0),
                      itemBuilder: (_, i) {
                        if (i == items.length) {
                          return Center(
                            child: TopBarButton(
                              label: 'Show more',
                              bold: true,
                              onPressed: () => setState(() => _limit += kPageSize),
                            ),
                          );
                        }
                        return switch (items[i]) {
                          final _Section s => ClaritySectionLabel(
                            '${s.title} · ${s.rxs.length}',
                            top: i == 0 ? 22 : 12,
                          ),
                          (rxs: final List<Prescription> row, first: final int first, dated: final bool dated) =>
                            Padding(
                              padding: const EdgeInsets.only(bottom: _gap),
                              child: _CardRow(rxs: row, perRow: perRow, firstIndex: first, showDate: dated),
                            ),
                          (panel: final List<Prescription> rows, first: final int first, dated: final bool dated) =>
                            Padding(
                              padding: const EdgeInsets.only(bottom: _gap),
                              child: FadeSlideIn(
                                key: ValueKey('list-${rows.first.id}'),
                                index: first,
                                // A separate card per prescription, so one customer
                                // can't run into the next under the same day.
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    for (var r = 0; r < rows.length; r++) ...[
                                      if (r > 0) const SizedBox(height: 10),
                                      RxRow(rx: rows[r], showDate: dated),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          _ => const SizedBox.shrink(),
                        };
                      },
                    ),
                  );
                },
              ),
              // Room to scroll the last card clear of the round +.
              SliverToBoxAdapter(child: SizedBox(height: 104 + MediaQuery.paddingOf(context).bottom)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The gap between cards.
const _gap = 12.0;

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
      icon: Icon(grid ? Icons.view_agenda_outlined : Icons.grid_view_rounded, size: 20, color: c.ink),
    );
  }
}

/// All, Today, Last 7 days, This month, Choose dates…
class _DateChips extends StatelessWidget {
  const _DateChips({required this.selected, required this.label, required this.onSelected});
  final _When selected;
  final String Function(_When) label;
  final ValueChanged<_When> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return SizedBox(
      height: 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: _When.values.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final w = _When.values[i];
          final on = w == selected;
          return Semantics(
            button: true,
            selected: on,
            child: Material(
              color: on ? c.ink : c.surface,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  if (!on || w == _When.custom) Motion.tick();
                  onSelected(w);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Center(
                    child: Text(
                      label(w),
                      style: inter(14, on ? c.onInk : c.ink, weight: on ? FontWeight.w600 : FontWeight.w500),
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

class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) => Container(
    height: 200,
    decoration: BoxDecoration(color: Clarity.of(context).surface, borderRadius: BorderRadius.circular(CRadius.card)),
  );
}

/// Two cards a row on a phone; fewer with large system text, more on tablets
/// and in landscape.
int _columns(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width - 40;
  final minCard = _cardPadding + MediaQuery.textScalerOf(context).scale(_cardText);
  return ((width + _gap) / (minCard + _gap)).floor().clamp(1, 4);
}

/// Splits a newest-first list into day headings: Today, Yesterday, Past week,
/// Earlier this month, then one per month.
List<_Section> _sections(List<Prescription> rxs) {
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
  for (final rx in rxs) {
    final title = titleOf(rx.date);
    if (out.isEmpty || out.last.title != title) {
      out.add((title: title, datedByTitle: title == 'Today' || title == 'Yesterday', rxs: []));
    }
    out.last.rxs.add(rx);
  }
  return out;
}

/// One row of cards. Each row is as tall as its tallest card, so the rows line
/// up however much each prescription holds.
class _CardRow extends StatelessWidget {
  const _CardRow({required this.rxs, required this.perRow, required this.firstIndex, required this.showDate});
  final List<Prescription> rxs;
  final int perRow;
  final int firstIndex;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var col = 0; col < perRow; col++) ...[
            if (col > 0) const SizedBox(width: _gap),
            Expanded(
              child: col < rxs.length
                  ? FadeSlideIn(
                      key: ValueKey(rxs[col].id),
                      index: firstIndex + col,
                      child: RxCard(rx: rxs[col], showDate: showDate),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ],
      ),
    );
  }
}

/// Narrowest a card can be and still show "R  -0.50 × 180": the card and
/// power-box padding, which stays fixed, plus the text, which grows with the
/// phone's font size.
const _cardPadding = 48.0;
const _cardText = 92.0;

/// A white rounded card that opens the prescription.
class _RxSurface extends StatelessWidget {
  const _RxSurface({required this.rx, required this.child});
  final Prescription rx;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Clarity.of(context).surface,
      borderRadius: BorderRadius.circular(CRadius.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/prescriptions/${rx.id}'),
        child: Semantics(
          button: true,
          // One sentence for screen readers instead of the fragments inside.
          label: RxCard._spoken(rx),
          excludeSemantics: true,
          child: child,
        ),
      ),
    );
  }
}

class RxCard extends StatelessWidget {
  const RxCard({super.key, required this.rx, this.showDate = true});
  final Prescription rx;

  /// Off under a "Today" or "Yesterday" heading, which already says it.
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return _RxSurface(
      rx: rx,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rx.customerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: inter(16, c.ink, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 1),
                      Text(rx.rxNo, maxLines: 1, overflow: TextOverflow.ellipsis, style: inter(13, c.secondary)),
                    ],
                  ),
                ),
                if (rx.photoPaths.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: SizedBox(width: 36, height: 36, child: PhotoImage(rx.photoPaths.first)),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(12)),
              child: rx.hasPower
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _EyeLine(label: 'R', p: rx.right),
                        const SizedBox(height: 4),
                        _EyeLine(label: 'L', p: rx.left),
                        if (_add(rx) case final add?) ...[
                          const SizedBox(height: 4),
                          Text(
                            'ADD $add',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: inter(
                              13,
                              c.secondary,
                              weight: FontWeight.w500,
                            ).copyWith(fontFeatures: clarityTabular),
                          ),
                        ],
                      ],
                    )
                  : Text(rx.photoPaths.isEmpty ? 'No power entered' : 'Photo only', style: inter(13, c.secondary)),
            ),
            if (showDate) ...[
              const Spacer(),
              const SizedBox(height: 8),
              Text(relativeDay(rx.date), maxLines: 1, overflow: TextOverflow.ellipsis, style: inter(13, c.secondary)),
            ],
          ],
        ),
      ),
    );
  }

  static String _spoken(Prescription rx) {
    String eye(String side, EyePower p) {
      if (p.sph == null && (p.cyl == null || p.cyl == 0)) return '$side eye not entered';
      final parts = ['$side eye ${Optics.power(p.sph ?? 0)}'];
      if (p.cyl != null && p.cyl != 0) parts.add('cylinder ${Optics.power(p.cyl)} axis ${p.axis ?? 'not entered'}');
      return parts.join(', ');
    }

    return [
      '${rx.customerName}, ${rx.rxNo}, ${relativeDay(rx.date)}',
      if (rx.hasPower) ...[
        eye('Right', rx.right),
        eye('Left', rx.left),
        if (_add(rx) case final add?) 'add $add',
      ] else
        'no power entered',
      if (rx.photoPaths.isNotEmpty) 'photo attached',
    ].join('. ');
  }

  /// "+2.00", or "+2.00 / +2.25" when the eyes differ; null when neither has one.
  static String? _add(Prescription rx) {
    final r = rx.right.add, l = rx.left.add;
    if (r == null && l == null) return null;
    if (r == null || l == null || r == l) return Optics.power(r ?? l);
    return '${Optics.power(r)} / ${Optics.power(l)}';
  }
}

/// One prescription as a compact card, for the list view: name and RX number,
/// then each eye's power on its own line.
class RxRow extends StatelessWidget {
  const RxRow({super.key, required this.rx, this.showDate = true});
  final Prescription rx;

  /// Off under a "Today" or "Yesterday" heading, which already says it.
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final power = inter(15, c.ink, weight: FontWeight.w500).copyWith(fontFeatures: clarityTabular);
    final side = inter(13, c.secondary).copyWith(fontFeatures: clarityTabular);
    // Each line: one eye's power on the left, a detail on the right
    // (RX number on the name line, then the date, then ADD).
    Widget line(Widget left, String? right) => Row(
      children: [
        Expanded(child: left),
        if (right != null) ...[const SizedBox(width: 12), Text(right, maxLines: 1, style: side)],
      ],
    );
    Widget eye(String label, EyePower p) {
      final hasCyl = p.cyl != null && p.cyl != 0;
      final text = p.sph == null && !hasCyl
          ? '—'
          : [Optics.power(p.sph ?? 0), if (hasCyl) '/ ${Optics.power(p.cyl)} × ${p.axis ?? '-'}'].join(' ');
      return Row(
        children: [
          SizedBox(
            width: 20,
            child: Text(label, style: inter(13, c.secondary, weight: FontWeight.w700)),
          ),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text == '—' ? inter(15, c.secondary) : power,
            ),
          ),
        ],
      );
    }

    final add = RxCard._add(rx);
    return _RxSurface(
      rx: rx,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            line(
              Row(
                children: [
                  Flexible(
                    child: Text(
                      rx.customerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: inter(16, c.ink, weight: FontWeight.w600),
                    ),
                  ),
                  if (rx.photoPaths.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Icon(Icons.image_outlined, size: 16, color: c.secondary),
                  ],
                ],
              ),
              rx.rxNo,
            ),
            const SizedBox(height: 6),
            if (rx.hasPower) ...[
              line(eye('R', rx.right), showDate ? relativeDay(rx.date) : null),
              const SizedBox(height: 2),
              line(eye('L', rx.left), add == null ? null : 'ADD $add'),
            ] else
              line(
                Text(rx.photoPaths.isEmpty ? 'No power entered' : 'Photo only', style: inter(15, c.secondary)),
                showDate ? relativeDay(rx.date) : null,
              ),
          ],
        ),
      ),
    );
  }
}

/// One eye in a card: SPH on the first line, CYL × AXIS beneath when there is one.
class _EyeLine extends StatelessWidget {
  const _EyeLine({required this.label, required this.p});
  final String label;
  final EyePower p;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final hasCyl = p.cyl != null && p.cyl != 0;
    final empty = p.sph == null && !hasCyl;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 18,
          child: Text(label, style: inter(13, c.secondary, weight: FontWeight.w700, height: 1.5)),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                empty ? '—' : Optics.power(p.sph ?? 0),
                maxLines: 1,
                style: inter(
                  15,
                  empty ? c.secondary : c.ink,
                  weight: FontWeight.w600,
                ).copyWith(fontFeatures: clarityTabular),
              ),
              if (hasCyl)
                Text(
                  '${Optics.power(p.cyl)} × ${p.axis ?? '-'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: inter(13, c.secondary).copyWith(fontFeatures: clarityTabular),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
