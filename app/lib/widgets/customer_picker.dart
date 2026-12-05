import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/models/customer.dart';
import '../data/providers.dart';
import '../data/repositories/repositories.dart' show kPageSize;
import '../data/search.dart';
import 'common.dart';

/// Bottom sheet to choose an existing customer or create a new one.
Future<Customer?> pickCustomer(BuildContext context) {
  return showModalBottomSheet<Customer>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _CustomerPickerSheet(),
  );
}

class _CustomerPickerSheet extends ConsumerStatefulWidget {
  const _CustomerPickerSheet();

  @override
  ConsumerState<_CustomerPickerSheet> createState() => _CustomerPickerSheetState();
}

class _CustomerPickerSheetState extends ConsumerState<_CustomerPickerSheet> {
  final _debounce = Debouncer();
  final _sticky = StickyValue<List<Customer>>();
  String _query = '';

  @override
  void dispose() {
    _debounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final searching = searchToken(_query) != null;
    final shown = _sticky
            .keep(searching ? ref.watch(customerSearchProvider(_query)) : ref.watch(customerPageProvider(kPageSize)))
            .value ??
        const <Customer>[];
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.82,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.sm, Space.sm),
              child: Row(
                children: [
                  Expanded(child: Text('Choose customer', style: context.text.titleLarge)),
                  TextButton.icon(
                    onPressed: () async {
                      final created = await context.push<Customer>('/customers/new');
                      if (created != null && context.mounted) Navigator.pop(context, created);
                    },
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text('New'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.page),
              child: SearchField(
                hint: 'Name or mobile number',
                onChanged: (v) => _debounce(() => setState(() => _query = v)),
              ),
            ),
            const SizedBox(height: Space.sm),
            Expanded(
              child: shown.isEmpty
                  ? EmptyState(
                      icon: Icons.person_search_outlined,
                      title: 'No customer found',
                      message: 'Check the spelling or add them as a new customer.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.only(bottom: Space.xl),
                      itemCount: shown.length,
                      separatorBuilder: (_, _) => const Divider(indent: 72),
                      itemBuilder: (_, i) {
                        final c = shown[i];
                        return GroupRow(
                          leading: Avatar(c.initials),
                          title: c.name,
                          subtitle: [if (c.mobile.isNotEmpty) c.mobile, if (c.city.isNotEmpty) c.city].join('  ·  '),
                          onTap: () => Navigator.pop(context, c),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
