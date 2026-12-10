import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/format.dart';
import '../../core/motion.dart';
import '../../data/models/customer.dart';
import '../../data/providers.dart';
import '../../data/repositories/repositories.dart' show kPageSize;
import '../../data/search.dart';
import '../../widgets/common.dart' show AsyncSliver, Debouncer, StickyValue;
import '../../widgets/tab_header.dart';

/// How many customers the shop has, counted by the server (about one read,
/// however many there are). Null offline.
final _customerCountProvider = FutureProvider.autoDispose<int?>((ref) => ref.watch(customerRepositoryProvider).count());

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
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final searching = searchToken(_query) != null;
    // Search asks the server; otherwise one page of customers by name.
    final customers = _sticky.keep(
      searching ? ref.watch(customerSearchProvider(_query)) : ref.watch(customerPageProvider(_limit)),
    );
    // What the customers on screen owe: read for them only, not from every unpaid bill.
    final dues = watchCustomerDues(ref, [for (final c in customers.value ?? const <Customer>[]) c.id]);
    // The whole shop's count, not just the page loaded. Counted again when the
    // list changes (a customer added, deleted or restored).
    final total = ref.watch(_customerCountProvider).value;
    ref.listen(customerPageProvider(_limit), (prev, next) {
      if (prev?.value != null && next.value != null && !identical(prev!.value, next.value)) {
        ref.invalidate(_customerCountProvider);
      }
    });

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.ground,
        body: SafeArea(
          bottom: false,
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(
                child: TabHeader(
                  title: 'Customers',
                  // In the title row, not a floating button: floating, it sat
                  // over the amounts due and the arrows at the right of the rows.
                  actions: [
                    PillButton(
                      label: 'Add',
                      icon: Icons.person_add_alt_1_rounded,
                      tooltip: 'New customer',
                      onPressed: () => context.push('/customers/new'),
                    ),
                  ],
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                sliver: SliverToBoxAdapter(
                  child: ClaritySearchField(
                    hint: 'Name, mobile or city',
                    label: 'Search customers',
                    onChanged: (v) => _debounce(() => setState(() => _query = v)),
                  ),
                ),
              ),
              AsyncSliver(
                value: customers,
                loading: const Padding(padding: EdgeInsets.fromLTRB(20, 54, 20, 0), child: _Placeholder()),
                builder: (list) {
                  if (list.isEmpty) {
                    return SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
                      sliver: SliverToBoxAdapter(
                        child: _Empty(
                          title: searching ? 'No match' : 'No customers yet',
                          message: searching
                              ? 'Nobody matches “${_query.trim()}”. Try the first letters of a name, or the mobile number.'
                              : 'Add your first customer to get started.',
                        ),
                      ),
                    );
                  }
                  final more = !searching && list.length >= _limit;
                  // The shop's total; while it's being counted (or offline), what's loaded.
                  final count = searching ? list.length : (more ? (total ?? list.length) : list.length);
                  final countText = searching
                      ? '$count match${count == 1 ? '' : 'es'}'
                      : '${more && total == null ? 'At least ' : ''}$count customer${count == 1 ? '' : 's'}';
                  // Alphabet headings help only in long lists; short lists stay as one group.
                  // Flattened into one entry per heading or row, so the list builds only
                  // the rows on screen (a long customer list no longer builds them all).
                  final useLetters = list.length > 15 && !searching;
                  final entries = <Object>[(label: countText, top: 22.0)];
                  String? letter;
                  for (var i = 0; i < list.length; i++) {
                    final cu = list[i];
                    final k = !useLetters ? '' : (cu.name.isEmpty ? '#' : cu.name[0].toUpperCase());
                    final starts = i == 0 || k != letter;
                    if (starts && k.isNotEmpty) entries.add((label: k, top: i == 0 ? 4.0 : 18.0));
                    letter = k;
                    final next = i + 1 < list.length ? list[i + 1] : null;
                    final nextKey = next == null || !useLetters
                        ? ''
                        : (next.name.isEmpty ? '#' : next.name[0].toUpperCase());
                    entries.add((customer: cu, first: starts, last: next == null || nextKey != k, n: i));
                  }
                  if (more) entries.add(#more);
                  return SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverList.builder(
                      itemCount: entries.length,
                      itemBuilder: (_, i) => switch (entries[i]) {
                        (label: final String label, top: final double top) => ClaritySectionLabel(label, top: top),
                        (customer: final Customer cu, first: final bool first, last: final bool last, n: final int n) =>
                          FadeSlideIn(
                            key: ValueKey(cu.id),
                            index: n,
                            child: ClarityGroupSlice(
                              first: first,
                              last: last,
                              indent: 74,
                              child: _CustomerRow(customer: cu, due: dues[cu.id]),
                            ),
                          ),
                        _ => Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Center(
                            child: TextButton(
                              onPressed: () => setState(() => _limit += kPageSize),
                              style: TextButton.styleFrom(
                                foregroundColor: c.accentText,
                                textStyle: inter(15, c.accentText, weight: FontWeight.w600),
                              ),
                              child: const Text('Show more'),
                            ),
                          ),
                        ),
                      },
                    ),
                  );
                },
              ),
              // Room to scroll the last row clear of the bottom bar.
              SliverToBoxAdapter(child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom)),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomerRow extends StatelessWidget {
  const _CustomerRow({required this.customer, this.due});
  final Customer customer;

  /// What they owe on delivered bills, or null if nothing.
  final double? due;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final cu = customer;
    final details = [if (cu.mobile.isNotEmpty) _spaced(cu.mobile), if (cu.city.isNotEmpty) cu.city].join(' · ');
    return Semantics(
      button: true,
      label: [cu.name, details, if (due != null) '${money(due!)} due'].where((s) => s.isNotEmpty).join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: () => context.push('/customers/${cu.id}'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              InitialsAvatar(name: cu.name, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cu.name,
                      style: inter(16, c.ink, weight: FontWeight.w500),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (details.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        details,
                        style: inter(14, c.secondary).copyWith(fontFeatures: clarityTabular),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              if (due != null) ...[
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(color: c.dueSoft, borderRadius: BorderRadius.circular(999)),
                  child: Text(
                    '${money(due!)} due',
                    style: inter(13, c.due, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, size: 22, color: c.secondary.withValues(alpha: 0.6)),
            ],
          ),
        ),
      ),
    );
  }

  /// "9898989898" → "98989 89898", the way Indian numbers are read out.
  static String _spaced(String mobile) {
    final m = mobile.trim();
    return RegExp(r'^\d{10}$').hasMatch(m) ? '${m.substring(0, 5)} ${m.substring(5)}' : m;
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.title, required this.message});
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
      child: Column(
        children: [
          Text(title, style: inter(16, c.ink, weight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(message, style: inter(14, c.secondary, height: 1.35), textAlign: TextAlign.center),
        ],
      ),
    );
  }
}

/// A quiet card the shape of the list, while it loads.
class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) => Container(
    height: 340,
    decoration: BoxDecoration(color: Clarity.of(context).surface, borderRadius: BorderRadius.circular(CRadius.card)),
  );
}
