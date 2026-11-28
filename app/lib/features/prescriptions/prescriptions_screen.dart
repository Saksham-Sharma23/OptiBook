import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models/prescription.dart';
import '../../data/providers.dart';
import '../../data/repositories/repositories.dart' show kPageSize;
import '../../data/search.dart';
import '../../widgets/common.dart';
import '../../widgets/photos.dart';
import '../../widgets/power_grid.dart';

class PrescriptionsScreen extends ConsumerStatefulWidget {
  const PrescriptionsScreen({super.key});

  @override
  ConsumerState<PrescriptionsScreen> createState() => _PrescriptionsScreenState();
}

class _PrescriptionsScreenState extends ConsumerState<PrescriptionsScreen> {
  final _debounce = Debouncer();
  final _sticky = StickyValue<List<Prescription>>();
  String _query = '';
  DateTimeRange? _range;
  int _limit = kPageSize;

  @override
  void dispose() {
    _debounce.dispose();
    super.dispose();
  }

  void _setRange(DateTimeRange? r) {
    _range = r;
    _limit = kPageSize;
    _sticky.reset();
  }

  bool _inRange(Prescription rx) {
    if (_range == null) return true;
    final d = DateTime(rx.date.year, rx.date.month, rx.date.day);
    return !d.isBefore(_range!.start) && !d.isAfter(_range!.end);
  }

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2015),
      lastDate: DateTime.now(),
      initialDateRange: _range,
    );
    if (r != null) setState(() => _setRange(r));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final searching = searchToken(_query) != null;
    // A search looks through every prescription (then the date range applies);
    // otherwise one page of the newest, from the server, within the range.
    final rxs = _sticky.keep(searching
        ? ref.watch(prescriptionSearchProvider(_query))
        : ref.watch(recentPrescriptionsProvider((limit: _limit, from: _range?.start, to: _range?.end))));
    return PageScaffold(
      title: 'Prescriptions',
      actions: [
        IconButton(
          tooltip: 'Filter by date',
          onPressed: _pickRange,
          icon: Icon(Icons.calendar_month_outlined, color: _range == null ? null : t.accent),
        ),
      ],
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
        if (_range != null)
          PagePad(
            top: Space.md,
            child: Row(
              children: [
                Text('${formatDate(_range!.start)} – ${formatDate(_range!.end)}', style: context.text.labelMedium),
                const Spacer(),
                TextButton(onPressed: () => setState(() => _setRange(null)), child: const Text('Clear')),
              ],
            ),
          ),
        AsyncSliver(
          value: rxs,
          builder: (list) {
            final shown = list.where(_inRange).toList();
            final filtered = searching || _range != null;
            if (shown.isEmpty) {
              return SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.remove_red_eye_outlined,
                  title: filtered ? 'Nothing found' : 'No prescriptions yet',
                  message: filtered ? 'Try another name or date range.' : 'Record a customer’s eye power with “New Rx”.',
                ),
              );
            }
            final more = !searching && list.length >= _limit;
            return SliverPadding(
              padding: const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.page, 0),
              sliver: SliverList.separated(
                itemCount: shown.length + (more ? 1 : 0),
                separatorBuilder: (_, _) => const SizedBox(height: Space.md),
                itemBuilder: (_, i) => i == shown.length
                    ? ShowMoreButton(onPressed: () => setState(() => _limit += kPageSize))
                    : FadeSlideIn(key: ValueKey(shown[i].id), index: i, child: RxCard(rx: shown[i])),
              ),
            );
          },
        ),
      ],
    );
  }
}

class RxCard extends StatelessWidget {
  const RxCard({super.key, required this.rx});
  final Prescription rx;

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
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(rx.customerName, style: context.text.titleMedium),
                        const SizedBox(height: 2),
                        Text('${rx.rxNo}  ·  ${relativeDay(rx.date)}', style: context.text.bodyMedium),
                      ],
                    ),
                  ),
                  if (rx.photoPaths.isNotEmpty)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(Radii.sm),
                      child: SizedBox(width: 44, height: 44, child: PhotoImage(rx.photoPaths.first)),
                    ),
                ],
              ),
              if (rx.hasPower) ...[
                const SizedBox(height: Space.md),
                Container(
                  padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.md, Space.xs),
                  decoration: BoxDecoration(color: t.surfaceMuted, borderRadius: BorderRadius.circular(Radii.md)),
                  child: PowerTable(right: rx.right, left: rx.left, compact: true),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
