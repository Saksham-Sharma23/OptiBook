import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models/customer.dart';
import '../../data/providers.dart';
import '../../data/repositories/repositories.dart' show kPageSize;
import '../../data/search.dart';
import '../../core/router.dart' show shellScaffoldKey;
import '../../widgets/common.dart';

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  final _debounce = Debouncer();
  final _sticky = StickyValue<List<Customer>>();
  String _query = '';
  int _limit = kPageSize;

  @override
  void dispose() {
    _debounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final searching = searchToken(_query) != null;
    // Search asks the server; otherwise one page of customers by name.
    final customers = _sticky.keep(
      searching ? ref.watch(customerSearchProvider(_query)) : ref.watch(customerPageProvider(_limit)),
    );
    // What the customers on screen owe: read for them only, not from every unpaid bill.
    final dues = watchCustomerDues(ref, [for (final c in customers.value ?? const <Customer>[]) c.id]);

    return PageScaffold(
      title: 'Customers',
      onMenu: () => shellScaffoldKey.currentState?.openDrawer(),
      // In the title row, not a floating button: floating, it sat over the
      // amounts due and the arrows at the right of the rows.
      actions: [
        FilledButton.icon(
          onPressed: () => context.push('/customers/new'),
          icon: const Icon(Icons.person_add_alt_1_rounded, size: 20),
          label: const Text('Add'),
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 40),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
        ),
      ],
      slivers: [
        PagePad(
          child: SearchField(
            hint: 'Name, mobile or city',
            onChanged: (v) => _debounce(() => setState(() => _query = v)),
          ),
        ),
        AsyncSliver(
          value: customers,
          builder: (list) {
            if (list.isEmpty) {
              return SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.people_outline,
                  title: searching ? 'No match' : 'No customers yet',
                  message: searching
                      ? 'Nobody matches “${_query.trim()}”. Try the first letters of a name, or the mobile number.'
                      : 'Add your first customer to get started.',
                ),
              );
            }
            // Alphabet headings help only in long lists; short lists stay as one group.
            final groups = <String, List<Customer>>{};
            final useLetters = list.length > 15 && !searching;
            for (final c in list) {
              final k = !useLetters
                  ? (searching ? 'Matches' : '${list.length} customers')
                  : (c.name.isEmpty ? '#' : c.name[0].toUpperCase());
              (groups[k] ??= []).add(c);
            }
            final more = !searching && list.length >= _limit;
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
                              subtitle: [if (c.mobile.isNotEmpty) c.mobile, if (c.city.isNotEmpty) c.city].join('  ·  '),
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
                  if (more) ShowMoreButton(onPressed: () => setState(() => _limit += kPageSize)),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
