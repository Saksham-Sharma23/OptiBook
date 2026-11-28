import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/models/trash.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';

/// Deleted customers, prescriptions and bills, restorable for 30 days.
class TrashScreen extends ConsumerWidget {
  const TrashScreen({super.key});

  static IconData _icon(String collection) => switch (collection) {
        'customers' => Icons.person_outline_rounded,
        'prescriptions' => Icons.remove_red_eye_outlined,
        _ => Icons.receipt_long_outlined,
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

  Future<void> _actions(BuildContext context, WidgetRef ref, TrashGroup g) async {
    final t = context.tokens;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(g.lead.title, style: ctx.text.titleLarge),
              const SizedBox(height: Space.xs),
              Text(
                [if (_along(g).isNotEmpty) 'With ${_along(g)}', 'Removed for good on ${formatDate(g.lead.purgeOn)}'].where((s) => s.isNotEmpty).join('  ·  '),
                style: ctx.text.bodyMedium,
              ),
              const SizedBox(height: Space.xl),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () => Navigator.pop(ctx, 'restore'),
                icon: const Icon(Icons.restore_rounded, size: 20),
                label: const Text('Restore'),
              ),
              const SizedBox(height: Space.sm),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => Navigator.pop(ctx, 'purge'),
                child: Text('Delete forever', style: TextStyle(color: t.danger)),
              ),
            ],
          ),
        ),
      ),
    );
    if (!context.mounted || choice == null) return;
    final trash = ref.read(trashRepositoryProvider);
    if (choice == 'restore') {
      await trash.restore(g.id);
      if (context.mounted) toast(context, 'Restored');
    } else {
      final ok = await confirm(
        context,
        title: 'Delete forever?',
        message: '${g.lead.title}${g.entries.length > 1 ? ' and what was deleted with it' : ''} will be removed for good. '
            'This cannot be undone.',
        action: 'Delete forever',
      );
      if (!ok) return;
      await trash.purge(g.id);
      if (context.mounted) toast(context, 'Deleted for good');
    }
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
    final t = context.tokens;
    final entries = ref.watch(trashProvider);
    final groups = TrashGroup.of(entries.value ?? const []);
    return PageScaffold(
      title: 'Trash',
      large: false,
      actions: [
        if (groups.isNotEmpty)
          TextButton(
            onPressed: () => _empty(context, ref, entries.value!.length),
            child: Text('Empty', style: TextStyle(color: t.danger)),
          ),
      ],
      slivers: [
        AsyncSliver(
          value: entries,
          builder: (_) => SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            sliver: SliverList.list(
              children: [
                const Note(
                  icon: Icons.info_outline_rounded,
                  text: 'Deleted customers, prescriptions and bills stay here for 30 days, then are removed for good. '
                      'Restoring a customer also brings back what was deleted with them.',
                ),
                if (groups.isEmpty)
                  const EmptyState(icon: Icons.delete_outline_rounded, title: 'Trash is empty')
                else ...[
                  const SectionLabel('Deleted'),
                  Group(
                    children: [
                      for (final g in groups)
                        GroupRow(
                          leading: Icon(_icon(g.lead.collection), color: t.textSecondary),
                          title: g.lead.title,
                          subtitle: [_deleted(g.lead.deletedAt), _along(g)]
                              .where((s) => s.isNotEmpty)
                              .join('  ·  '),
                          chevron: true,
                          onTap: () => _actions(context, ref, g),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
