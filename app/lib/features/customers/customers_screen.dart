import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models/customer.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final customers = ref.watch(customersProvider);
    final dues = <String, double>{};
    for (final b in ref.watch(dueBillsProvider).value ?? const []) {
      dues[b.customerId] = (dues[b.customerId] ?? 0) + b.balance;
    }

    return PageScaffold(
      title: 'Customers',
      fab: FloatingActionButton.extended(
        heroTag: 'customers-fab',
        onPressed: () => context.push('/customers/new'),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add customer'),
      ),
      slivers: [
        PagePad(child: SearchField(hint: 'Name, mobile or city', onChanged: (v) => setState(() => _query = v))),
        AsyncSliver(
          value: customers,
          builder: (list) {
            final shown = list.where((c) => c.matches(_query)).toList();
            if (shown.isEmpty) {
              return SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.people_outline,
                  title: list.isEmpty ? 'No customers yet' : 'No match',
                  message: list.isEmpty ? 'Add your first customer to get started.' : 'Nobody matches “$_query”.',
                ),
              );
            }
            // Alphabet headings help only in long lists; short lists stay as one group.
            final groups = <String, List<Customer>>{};
            final useLetters = shown.length > 15 && _query.isEmpty;
            for (final c in shown) {
              final k = !useLetters ? '${shown.length} customers' : (c.name.isEmpty ? '#' : c.name[0].toUpperCase());
              (groups[k] ??= []).add(c);
            }
            var index = 0;
            return SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: Space.page),
              sliver: SliverList.list(
                children: [
                  for (final e in groups.entries) ...[
                    SectionLabel(e.key, top: Space.lg),
                    FadeSlideIn(
                      index: index++,
                      child: Group(
                        children: [
                          for (final c in e.value)
                            GroupRow(
                              leading: Avatar(c.initials),
                              title: c.name,
                              subtitle: [c.mobile, if (c.city.isNotEmpty) c.city].join('  ·  '),
                              trailing: dues[c.id] == null
                                  ? null
                                  : Text('${money(dues[c.id]!)} due',
                                      style: context.text.labelMedium?.copyWith(
                                          color: t.danger, fontWeight: FontWeight.w600, fontFeatures: tabular)),
                              chevron: true,
                              onTap: () => context.push('/customers/${c.id}'),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
