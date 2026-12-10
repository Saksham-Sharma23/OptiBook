import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/clarity.dart';
import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/optics.dart';
import '../../data/models/prescription.dart';
import '../../data/photos/photo_sync.dart';
import '../../data/providers.dart';
import '../../widgets/clarity_page.dart';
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
    if (!context.mounted) return;
    if (!await runWithProgress(context, 'Moving to Trash…', () => prescriptions.delete(rx.id))) return;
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

    final parts = [
      diff('Right', before.right.sph, now.right.sph),
      diff('Left', before.left.sph, now.left.sph),
    ].where((s) => s.isNotEmpty);
    return parts.isEmpty ? '' : 'SPH change: ${parts.join(', ')}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    final value = ref.watch(prescriptionProvider(prescriptionId));
    final rx = value.value;
    if (rx == null) {
      // Loading placeholder, error, or (only once loaded) "not found".
      return detailPage<Prescription>(
        value: value,
        notFound: 'Prescription not found',
        icon: Icons.search_off,
        builder: (_) => const SizedBox(),
      );
    }
    final history = ref.watch(customerPrescriptionsProvider(rx.customerId)).value ?? const <Prescription>[];
    final older = history.where((r) => r.id != rx.id && r.date.isBefore(rx.date)).toList();
    final previous = older.isEmpty ? null : older.first;
    final shop = ref.watch(settingsProvider).value?.name ?? 'OptiBook';
    final hasAdd = rx.right.add != null || rx.left.add != null;
    final details = [
      if (rx.ipdDistance != null || rx.ipdNear != null) ('IPD', '${_mm(rx.ipdDistance)} / ${_mm(rx.ipdNear)} mm'),
      if (rx.checkedBy.isNotEmpty) ('Checked by', rx.checkedBy),
      if (rx.doctorName.isNotEmpty) ('Doctor', rx.doctorName),
      ('Source', rx.source.label),
    ];
    BoxDecoration card() => BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card));
    Widget round(IconData icon, String tip, VoidCallback onTap) => IconButton(
      tooltip: tip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: c.surface,
        fixedSize: const Size.square(40),
        minimumSize: const Size.square(40),
      ),
      icon: Icon(icon, size: 19, color: c.ink),
    );

    return ClarityPage(
      actions: [
        round(
          Icons.ios_share_rounded,
          'Share',
          () => SharePlus.instance.share(ShareParams(text: _shareText(rx, shop))),
        ),
        const SizedBox(width: 8),
        round(Icons.edit_outlined, 'Edit', () => context.push('/prescriptions/${rx.id}/edit')),
        const SizedBox(width: 8),
        PopupMenuButton<String>(
          tooltip: 'More',
          color: c.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CRadius.card)),
          position: PopupMenuPosition.under,
          onSelected: (v) {
            if (v == 'delete') _delete(context, ref, rx);
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'delete',
              child: Row(
                children: [
                  Icon(Icons.delete_outline_rounded, size: 20, color: c.due),
                  const SizedBox(width: 14),
                  Text('Delete', style: inter(16, c.due, weight: FontWeight.w500)),
                ],
              ),
            ),
          ],
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle),
            child: Icon(Icons.more_horiz_rounded, color: c.ink, size: 22),
          ),
        ),
      ],
      bottom: ClarityButton(
        label: 'New order with this power',
        onPressed: () => context.push('/bills/new?customerId=${rx.customerId}&rxId=${rx.id}'),
      ),
      children: [
        Semantics(
          header: true,
          child: Text(
            rx.rxNo,
            style: inter(
              32,
              c.ink,
              weight: FontWeight.w700,
              spacing: -1,
              height: 1.15,
            ).copyWith(fontFeatures: clarityTabular),
          ),
        ),
        const SizedBox(height: 4),
        Text('${rx.type.label} · ${formatDate(rx.date)}', style: inter(15, c.secondary)),
        const SizedBox(height: 18),
        if (rx.hasTemporaryNumber)
          const AfterDelay(
            child: Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: ClarityNotice(
                icon: Icons.cloud_off_outlined,
                text:
                    'Saved offline with a temporary number. The permanent RX number is given automatically '
                    'when you’re back online.',
              ),
            ),
          ),
        ClarityGroup(
          children: [
            ClarityRow(
              leading: InitialsAvatar(name: rx.customerName, size: 44),
              title: rx.customerName,
              titleWeight: FontWeight.w500,
              subtitle: [if (rx.customerMobile.isNotEmpty) rx.customerMobile, formatDate(rx.date)].join(' · '),
              chevron: true,
              onTap: () => context.push('/customers/${rx.customerId}'),
            ),
          ],
        ),
        ClaritySectionLabel(rx.type.label),
        FadeSlideIn(
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
            decoration: card(),
            child: PowerTable(right: rx.right, left: rx.left),
          ),
        ),
        if (hasAdd) ...[
          const ClaritySectionLabel('Reading power (SPH + ADD)'),
          FadeSlideIn(
            index: 1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
              decoration: card(),
              child: PowerTable(right: Optics.nearPower(rx.right), left: Optics.nearPower(rx.left), compact: true),
            ),
          ),
        ],
        const ClaritySectionLabel('Details'),
        ClarityGroup(
          children: [
            for (final d in details) ClarityRow(title: d.$1, value: d.$2),
            if (rx.remarks.isNotEmpty) ClarityRow(title: 'Remarks', subtitle: rx.remarks),
          ],
        ),
        const ClaritySectionLabel('Photo'),
        PhotoStrip(paths: rx.photoPaths),
        if (rx.localPhotos.isNotEmpty && !ref.watch(isDemoProvider))
          ClarityFootnote(
            ref.watch(photoSyncProvider).connected == false
                ? 'Not in Google Drive yet. Connect Drive in Settings to back it up.'
                : 'Uploading to your Google Drive…',
          ),
        if (rx.notes.isNotEmpty) ...[
          const ClaritySectionLabel('Private notes'),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 16, 14),
            decoration: card(),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline_rounded, size: 18, color: c.secondary),
                const SizedBox(width: 10),
                Expanded(child: Text(rx.notes, style: inter(15, c.ink, height: 1.45))),
              ],
            ),
          ),
        ],
        if (previous != null) ...[
          ClaritySectionLabel('Previous visit · ${formatDate(previous.date)}'),
          Material(
            color: c.surface,
            borderRadius: BorderRadius.circular(CRadius.card),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.push('/prescriptions/${previous.id}'),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PowerTable(right: previous.right, left: previous.left, compact: true),
                    if (_changeSummary(previous, rx).isNotEmpty) ...[
                      Divider(height: 20, thickness: 1, color: c.hairline),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          _changeSummary(previous, rx),
                          style: inter(14, c.secondary, weight: FontWeight.w500).copyWith(fontFeatures: clarityTabular),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
