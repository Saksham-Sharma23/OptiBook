import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/optics.dart';
import '../../core/theme.dart';
import '../../data/models/prescription.dart';
import '../../data/providers.dart';
import '../../data/repositories/repositories.dart' show kPageSize;
import '../../data/search.dart';
import '../../widgets/common.dart';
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
    return PageScaffold(
      title: 'Prescriptions',
      controller: _scroll,
      fab: FloatingActionButton.extended(
        heroTag: 'rx-fab',
        onPressed: () => context.push('/prescriptions/new'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Rx'),
      ),
      slivers: [
        PagePad(
          child: SearchField(
            hint: 'Name, mobile or RX number',
            onChanged: (v) => _debounce(() => setState(() => _query = v)),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.only(top: Space.md),
          sliver: SliverToBoxAdapter(
            child: FilterBar<_When>(values: _When.values, selected: _when, label: _chipLabel, onSelected: _choose),
          ),
        ),
        AsyncSliver(
          value: rxs,
          loading: grid ? const _GridSkeleton() : null,
          builder: (list) {
            final shown = list.where(_inRange).toList();
            final filtered = searching || _range != null;
            if (shown.isEmpty) {
              return SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.remove_red_eye_outlined,
                  title: filtered ? 'Nothing found' : 'No prescriptions yet',
                  message: filtered
                      ? 'Try another name or date range.'
                      : 'Record a customer’s eye power with “New Rx”.',
                  action: _range == null
                      ? null
                      : OutlinedButton(
                          onPressed: () => setState(() => _setRange(_When.all, null)),
                          child: const Text('Show all dates'),
                        ),
                ),
              );
            }
            final more = !searching && list.length >= _limit;
            final perRow = _columns(context);
            // Flatten into what the list scrolls through: a heading, then that
            // day's cards a row at a time (grid), or its rows in one panel (list).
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
              padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, 0),
              sliver: SliverList.builder(
                itemCount: items.length + (more ? 1 : 0),
                itemBuilder: (_, i) {
                  if (i == items.length) {
                    return ShowMoreButton(onPressed: () => setState(() => _limit += kPageSize));
                  }
                  return switch (items[i]) {
                    // The first heading also carries the grid / list switch,
                    // right under the date chips, as in Drive or Files. The
                    // button is 48dp tall, so less space above keeps the gap.
                    final _Section s => SectionLabel(
                      '${s.title} · ${s.rxs.length}',
                      top: i == 0 ? Space.xs : Space.xl - Space.md,
                      trailing: i == 0 ? const ViewToggleButton(page: _kPage) : null,
                    ),
                    (rxs: final List<Prescription> row, first: final int first, dated: final bool dated) => Padding(
                      padding: const EdgeInsets.only(bottom: Space.md),
                      child: _CardRow(rxs: row, perRow: perRow, firstIndex: first, showDate: dated),
                    ),
                    (panel: final List<Prescription> rows, first: final int first, dated: final bool dated) => Padding(
                      padding: const EdgeInsets.only(bottom: Space.md),
                      child: FadeSlideIn(
                        key: ValueKey('list-${rows.first.id}'),
                        index: first,
                        // A separate card per prescription, so one customer
                        // can't run into the next under the same day.
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var r = 0; r < rows.length; r++) ...[
                              if (r > 0) const SizedBox(height: Space.sm),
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
      ],
    );
  }
}

/// Two cards a row on a phone; fewer with large system text, more on tablets
/// and in landscape.
int _columns(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width - 2 * Space.page;
  final minCard = _cardPadding + MediaQuery.textScalerOf(context).scale(_cardText);
  return ((width + Space.md) / (minCard + Space.md)).floor().clamp(1, 4);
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
          for (var c = 0; c < perRow; c++) ...[
            if (c > 0) const SizedBox(width: Space.md),
            Expanded(
              child: c < rxs.length
                  ? FadeSlideIn(
                      key: ValueKey(rxs[c].id),
                      index: firstIndex + c,
                      child: RxCard(rx: rxs[c], showDate: showDate),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ],
      ),
    );
  }
}

/// Card-shaped placeholders while the first page loads.
class _GridSkeleton extends StatelessWidget {
  const _GridSkeleton();

  @override
  Widget build(BuildContext context) {
    final perRow = _columns(context);
    return Semantics(
      label: 'Loading',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SkeletonBox(width: 90, height: 12),
            const SizedBox(height: Space.md),
            for (var r = 0; r < 2; r++) ...[
              Row(
                children: [
                  for (var c = 0; c < perRow; c++) ...[
                    if (c > 0) const SizedBox(width: Space.md),
                    const Expanded(child: SkeletonBox(height: 190, radius: Radii.lg)),
                  ],
                ],
              ),
              const SizedBox(height: Space.md),
            ],
          ],
        ),
      ),
    );
  }
}

/// Narrowest a card can be and still show "R  -0.50 × 180": the card and
/// power-box padding, which stays fixed, plus the text, which grows with the
/// phone's font size.
const _cardPadding = 4 * Space.md;
const _cardText = 92.0;

class RxCard extends StatelessWidget {
  const RxCard({super.key, required this.rx, this.showDate = true});
  final Prescription rx;

  /// Off under a "Today" or "Yesterday" heading, which already says it.
  final bool showDate;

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
        onTap: () => context.push('/prescriptions/${rx.id}'),
        // One sentence for screen readers instead of the fragments below.
        semanticLabel: _spoken(rx),
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.all(Space.md),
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
                            style: context.text.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(rx.rxNo, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                        ],
                      ),
                    ),
                    if (rx.photoPaths.isNotEmpty) ...[
                      const SizedBox(width: Space.sm),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(Radii.sm),
                        child: SizedBox(width: 36, height: 36, child: PhotoImage(rx.photoPaths.first)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: Space.md),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
                  decoration: BoxDecoration(color: t.surfaceMuted, borderRadius: BorderRadius.circular(Radii.md)),
                  child: rx.hasPower
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _EyeLine(label: 'R', p: rx.right),
                            const SizedBox(height: Space.xs),
                            _EyeLine(label: 'L', p: rx.left),
                            if (_add(rx) case final add?) ...[
                              const SizedBox(height: Space.xs),
                              Text(
                                'ADD $add',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: context.text.bodySmall?.copyWith(fontFeatures: tabular),
                              ),
                            ],
                          ],
                        )
                      : Text(rx.photoPaths.isEmpty ? 'No power entered' : 'Photo only', style: context.text.bodySmall),
                ),
                if (showDate) ...[
                  const Spacer(),
                  const SizedBox(height: Space.sm),
                  Text(
                    relativeDay(rx.date),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodySmall,
                  ),
                ],
              ],
            ),
          ),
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

/// One prescription as a compact row, for the list view: name and RX number,
/// then each eye's power on its own line.
class RxRow extends StatelessWidget {
  const RxRow({super.key, required this.rx, this.showDate = true});
  final Prescription rx;

  /// Off under a "Today" or "Yesterday" heading, which already says it.
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final power = context.text.bodyMedium?.copyWith(color: t.text, fontFeatures: tabular);
    final side = context.text.bodySmall?.copyWith(fontFeatures: tabular);
    // Each line: one eye's power on the left, a detail on the right
    // (RX number on the name line, then the date, then ADD).
    Widget line(Widget left, String? right) => Row(
      children: [
        Expanded(child: left),
        if (right != null) ...[const SizedBox(width: Space.md), Text(right, maxLines: 1, style: side)],
      ],
    );
    Widget eye(String label, EyePower p) {
      final hasCyl = p.cyl != null && p.cyl != 0;
      final text = p.sph == null && !hasCyl
          ? '—'
          : [Optics.power(p.sph ?? 0), if (hasCyl) '/ ${Optics.power(p.cyl)} × ${p.axis ?? '-'}'].join(' ');
      return Row(
        children: [
          SizedBox(width: 18, child: Text(label, style: context.text.labelMedium)),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text == '—' ? context.text.bodyMedium : power,
            ),
          ),
        ],
      );
    }

    final add = RxCard._add(rx);
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: t.border),
      ),
      child: Pressable(
        onTap: () => context.push('/prescriptions/${rx.id}'),
        semanticLabel: RxCard._spoken(rx),
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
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
                          style: context.text.titleMedium,
                        ),
                      ),
                      if (rx.photoPaths.isNotEmpty) ...[
                        const SizedBox(width: Space.sm),
                        Icon(Icons.image_outlined, size: 16, color: t.textSecondary),
                      ],
                    ],
                  ),
                  rx.rxNo,
                ),
                const SizedBox(height: Space.xs),
                if (rx.hasPower) ...[
                  line(eye('R', rx.right), showDate ? relativeDay(rx.date) : null),
                  line(eye('L', rx.left), add == null ? null : 'ADD $add'),
                ] else
                  line(
                    Text(rx.photoPaths.isEmpty ? 'No power entered' : 'Photo only', style: context.text.bodyMedium),
                    showDate ? relativeDay(rx.date) : null,
                  ),
              ],
            ),
          ),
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
    final t = context.tokens;
    final hasCyl = p.cyl != null && p.cyl != 0;
    final empty = p.sph == null && !hasCyl;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 18, child: Text(label, style: context.text.labelMedium?.copyWith(height: 1.45))),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                empty ? '—' : Optics.power(p.sph ?? 0),
                maxLines: 1,
                style: context.text.titleSmall?.copyWith(fontFeatures: tabular, color: empty ? t.textSecondary : null),
              ),
              if (hasCyl)
                Text(
                  '${Optics.power(p.cyl)} × ${p.axis ?? '-'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.bodySmall?.copyWith(fontFeatures: tabular),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
