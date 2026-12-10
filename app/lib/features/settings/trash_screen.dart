import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/format.dart';
import '../../data/models/trash.dart';
import '../../data/providers.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart' show confirm, toast;

/// Deleted customers, prescriptions and bills, restorable for 30 days.
class TrashScreen extends ConsumerWidget {
  const TrashScreen({super.key});

  static IconData _icon(String collection) => switch (collection) {
    'prescriptions' => Icons.remove_red_eye_outlined,
    _ => Icons.receipt_long_outlined,
  };

  static String _kind(String collection) => switch (collection) {
    'customers' => 'Customer',
    'prescriptions' => 'Prescription',
    _ => 'Bill',
  };

  /// What was deleted with the lead record, e.g. "2 Rx, 1 bill".
  static String _along(TrashGroup g) {
    final rx = g.count('prescriptions');
    final bills = g.count('bills');
    return [if (rx > 0) '$rx Rx', if (bills > 0) '$bills bill${bills == 1 ? '' : 's'}'].join(', ');
  }

  /// "Deleted today", "Deleted 3 days ago", "Deleted on 2 Nov 2026".
  static String _deleted(DateTime d) {
    final r = relativeDay(d);
    return 'Deleted ${RegExp(r'^\d+ [A-Z]').hasMatch(r) ? 'on $r' : r.toLowerCase()}';
  }

  Future<void> _restore(BuildContext context, WidgetRef ref, TrashGroup g) async {
    await ref.read(trashRepositoryProvider).restore(g.id);
    if (context.mounted) toast(context, 'Restored ${g.lead.title}');
  }

  Future<void> _actions(BuildContext context, WidgetRef ref, TrashGroup g) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Clarity.of(context).surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(CRadius.sheet))),
      builder: (ctx) {
        final c = Clarity.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(g.lead.title, style: inter(22, c.ink, weight: FontWeight.w700, spacing: -0.4)),
                const SizedBox(height: 4),
                Text(
                  [
                    if (_along(g).isNotEmpty) 'With ${_along(g)}',
                    'Removed for good on ${formatDate(g.lead.purgeOn)}',
                  ].join(' · '),
                  style: inter(15, c.secondary, height: 1.4),
                ),
                const SizedBox(height: 22),
                ClarityButton(label: 'Restore', onPressed: () => Navigator.pop(ctx, 'restore')),
                const SizedBox(height: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: c.due,
                    minimumSize: const Size.fromHeight(48),
                    textStyle: inter(16, c.due, weight: FontWeight.w600),
                  ),
                  onPressed: () => Navigator.pop(ctx, 'purge'),
                  child: const Text('Delete forever'),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!context.mounted || choice == null) return;
    if (choice == 'restore') return _restore(context, ref, g);
    final ok = await confirm(
      context,
      title: 'Delete forever?',
      message:
          '${g.lead.title}${g.entries.length > 1 ? ' and what was deleted with it' : ''} will be removed for good. '
          'This cannot be undone.',
      action: 'Delete forever',
    );
    if (!ok) return;
    await ref.read(trashRepositoryProvider).purge(g.id);
    if (context.mounted) toast(context, 'Deleted for good');
  }

  Future<void> _empty(BuildContext context, WidgetRef ref, int count) async {
    final ok = await confirm(
      context,
      title: 'Empty Trash?',
      message: '$count item${count == 1 ? '' : 's'} will be removed for good. This cannot be undone.',
      action: 'Empty Trash',
    );
    if (!ok) return;
    await ref.read(trashRepositoryProvider).empty();
    if (context.mounted) toast(context, 'Trash emptied');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    final entries = ref.watch(trashProvider);
    final groups = TrashGroup.of(entries.value ?? const []);
    return ClarityPage(
      title: 'Trash',
      actions: [
        if (groups.isNotEmpty)
          TopBarButton(label: 'Empty', color: c.due, onPressed: () => _empty(context, ref, entries.value!.length)),
      ],
      children: [
        Text(
          'Deleted customers, prescriptions and bills stay here for 30 days, then are removed for good. '
          'Restoring a customer also brings back what was deleted with them.',
          style: inter(15, c.secondary, height: 1.45),
        ),
        const SizedBox(height: 20),
        if (entries.hasError && !entries.hasValue)
          const ClarityNotice(danger: true, text: 'Couldn’t load the Trash. Check the internet connection.')
        else if (!entries.hasValue)
          Container(
            height: 140,
            decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
          )
        else if (groups.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
            decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
            child: Column(
              children: [
                Icon(Icons.delete_outline_rounded, size: 28, color: c.secondary),
                const SizedBox(height: 8),
                Text('Trash is empty', style: inter(16, c.ink, weight: FontWeight.w600)),
              ],
            ),
          )
        else
          ClarityGroup(
            indent: 70,
            children: [
              for (final g in groups)
                ClarityRow(
                  leading: g.lead.collection == 'customers'
                      ? InitialsAvatar(name: g.lead.title)
                      : IconTile(
                          icon: Icon(_icon(g.lead.collection), size: 20, color: c.secondary),
                          color: c.field,
                        ),
                  title: g.lead.title,
                  titleWeight: FontWeight.w500,
                  subtitle: [
                    _kind(g.lead.collection),
                    _along(g),
                    _deleted(g.lead.deletedAt),
                  ].where((s) => s.isNotEmpty).join(' · '),
                  trailing: FilledButton(
                    onPressed: () => _restore(context, ref, g),
                    style: FilledButton.styleFrom(
                      backgroundColor: c.accentSoft,
                      foregroundColor: c.accentText,
                      elevation: 0,
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: const StadiumBorder(),
                      textStyle: inter(14, c.accentText, weight: FontWeight.w600),
                    ),
                    child: Text('Restore', semanticsLabel: 'Restore ${g.lead.title}'),
                  ),
                  onTap: () => _actions(context, ref, g),
                ),
            ],
          ),
        if (groups.isNotEmpty) const ClarityFootnote('Tap an item to delete it forever.', center: true),
      ],
    );
  }
}
