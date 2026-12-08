import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/optics.dart';
import '../../core/theme.dart';
import '../../data/models/prescription.dart';
import '../../data/photos/photo_sync.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../widgets/photos.dart';
import '../../widgets/power_grid.dart';

class PrescriptionDetailScreen extends ConsumerWidget {
  const PrescriptionDetailScreen({super.key, required this.prescriptionId});
  final String prescriptionId;

  String _shareText(Prescription rx, String shop) {
    String eye(String label, EyePower p) => '$label: ${Optics.summary(p)}';
    return [
      '$shop · Prescription ${rx.rxNo}',
      '${rx.customerName} · ${formatDate(rx.date)}',
      '',
      eye('Right (OD)', rx.right),
      eye('Left (OS)', rx.left),
      if (rx.ipdDistance != null) 'IPD: ${rx.ipdDistance} mm${rx.ipdNear != null ? ' / near ${rx.ipdNear} mm' : ''}',
      if (rx.remarks.isNotEmpty) 'Remarks: ${rx.remarks}',
    ].join('\n');
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Prescription rx) async {
    final ok = await confirm(
      context,
      title: 'Delete ${rx.rxNo}?',
      message: 'The prescription moves to Trash. You can restore it from Settings for 30 days.',
    );
    if (!ok) return;
    final trash = ref.read(trashRepositoryProvider);
    final prescriptions = ref.read(prescriptionRepositoryProvider);
    if (!context.mounted || !await runWithProgress(context, 'Moving to Trash…', () => prescriptions.delete(rx.id))) return;
    if (context.mounted) {
      toast(context, 'Moved to Trash', actionLabel: 'Undo', onAction: () => trash.restore(rx.id));
      context.pop();
    }
  }

  static String _mm(double? v) => v == null ? '—' : (v % 1 == 0 ? v.toInt().toString() : v.toString());

  String _changeSummary(Prescription before, Prescription now) {
    String diff(String eye, double? a, double? b) {
      if (a == null || b == null) return '';
      final d = b - a;
      if (d.abs() < 0.001) return '$eye unchanged';
      return '$eye ${d > 0 ? '+' : '−'}${d.abs().toStringAsFixed(2)}';
    }

    final parts = [diff('Right', before.right.sph, now.right.sph), diff('Left', before.left.sph, now.left.sph)].where((s) => s.isNotEmpty);
    return parts.isEmpty ? '' : 'SPH change: ${parts.join(', ')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final value = ref.watch(prescriptionProvider(prescriptionId));
    final rx = value.value;
    if (rx == null) {
      // Loading placeholder, error, or (only once loaded) "not found".
      return detailPage<Prescription>(
          value: value, notFound: 'Prescription not found', icon: Icons.search_off, builder: (_) => const SizedBox());
    }
    final history = ref.watch(customerPrescriptionsProvider(rx.customerId)).value ?? const <Prescription>[];
    final older = history.where((r) => r.id != rx.id && r.date.isBefore(rx.date)).toList();
    final previous = older.isEmpty ? null : older.first;
    final shop = ref.watch(settingsProvider).value?.name ?? 'OptiBook';
    final hasAdd = rx.right.add != null || rx.left.add != null;
    final details = [
      if (rx.ipdDistance != null || rx.ipdNear != null)
        ('IPD', '${_mm(rx.ipdDistance)} / ${_mm(rx.ipdNear)} mm'),
      if (rx.checkedBy.isNotEmpty) ('Checked by', rx.checkedBy),
      if (rx.doctorName.isNotEmpty) ('Doctor', rx.doctorName),
      ('Source', rx.source.label),
      if (rx.remarks.isNotEmpty) ('Remarks', rx.remarks),
    ];

    return PageScaffold(
      title: rx.rxNo,
      large: false,
      actions: [
        IconButton(
          tooltip: 'Share',
          onPressed: () => SharePlus.instance.share(ShareParams(text: _shareText(rx, shop))),
          icon: const Icon(Icons.ios_share_rounded),
        ),
        IconButton(tooltip: 'Edit', onPressed: () => context.push('/prescriptions/${rx.id}/edit'), icon: const Icon(Icons.edit_outlined)),
        PopupMenuButton<String>(
          tooltip: 'More',
          onSelected: (v) {
            if (v == 'delete') _delete(context, ref, rx);
          },
          itemBuilder: (_) => [PopupMenuItem(value: 'delete', child: Text('Delete', style: TextStyle(color: t.danger)))],
        ),
      ],
      bottomBar: BottomActionBar(
        child: FilledButton(
          onPressed: () => context.push('/bills/new?customerId=${rx.customerId}&rxId=${rx.id}'),
          child: const Text('New order with this power'),
        ),
      ),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          sliver: SliverList.list(
            children: [
              if (rx.hasTemporaryNumber)
                const AfterDelay(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: Space.md),
                    child: Note(
                      icon: Icons.cloud_off_outlined,
                      tone: 'warning',
                      text: 'Saved offline with a temporary number. The permanent RX number is given automatically '
                          'when you’re back online.',
                    ),
                  ),
                ),
              Group(
                children: [
                  GroupRow(
                    leading: Avatar(initialsOf(rx.customerName)),
                    title: rx.customerName,
                    subtitle: [if (rx.customerMobile.isNotEmpty) rx.customerMobile, formatDate(rx.date)].join('  ·  '),
                    chevron: true,
                    onTap: () => context.push('/customers/${rx.customerId}'),
                  ),
                ],
              ),
              SectionLabel(rx.type.label),
              FadeSlideIn(
                child: Panel(
                  padding: const EdgeInsets.fromLTRB(Space.md, Space.lg, Space.md, Space.md),
                  child: PowerTable(right: rx.right, left: rx.left),
                ),
              ),
              if (hasAdd) ...[
                const SectionLabel('Reading power (SPH + ADD)'),
                FadeSlideIn(
                  index: 1,
                  child: Panel(
                    padding: const EdgeInsets.fromLTRB(Space.md, Space.lg, Space.md, Space.md),
                    child: PowerTable(right: Optics.nearPower(rx.right), left: Optics.nearPower(rx.left), compact: true),
                  ),
                ),
              ],
              const SectionLabel('Details'),
              Panel(
                padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
                child: Column(children: [for (final d in details) KeyValue(d.$1, d.$2, padding: 7)]),
              ),
              const SectionLabel('Photo'),
              PhotoStrip(paths: rx.photoPaths),
              if (rx.localPhotos.isNotEmpty && !ref.watch(isDemoProvider)) ...[
                const SizedBox(height: Space.sm),
                Text(
                  ref.watch(photoSyncProvider).connected == false
                      ? 'Not in Google Drive yet. Connect Drive in Settings to back it up.'
                      : 'Uploading to your Google Drive…',
                  style: context.text.bodySmall,
                ),
              ],
              if (rx.notes.isNotEmpty) ...[
                const SectionLabel('Private notes'),
                Note(text: rx.notes, icon: Icons.lock_outline_rounded),
              ],
              if (previous != null) ...[
                SectionLabel('Previous visit · ${formatDate(previous.date)}'),
                Panel(
                  padding: const EdgeInsets.fromLTRB(Space.md, Space.lg, Space.md, Space.md),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      PowerTable(right: previous.right, left: previous.left, compact: true),
                      if (_changeSummary(previous, rx).isNotEmpty) ...[
                        const SizedBox(height: Space.md),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.xs),
                          child: Text(_changeSummary(previous, rx), style: context.text.bodyMedium?.copyWith(fontFeatures: tabular)),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
