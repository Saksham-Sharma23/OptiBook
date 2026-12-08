import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models/bill.dart' show ItemCategory;
import '../../data/models/shop.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../billing/bill_form_screen.dart' show guessCategory;

/// The shop's usual prices (☰ → Price list): frames, lenses, services, to look up
/// at the counter. Stored with the shop, so every phone signed in to it sees the
/// same list. Grouped by kind, A to Z.
class PriceListScreen extends ConsumerStatefulWidget {
  const PriceListScreen({super.key});

  @override
  ConsumerState<PriceListScreen> createState() => _PriceListScreenState();
}

/// One entry and where it sits in the stored list (edits and deletes go by position).
typedef _Entry = ({int index, PriceItem item});

class _PriceListScreenState extends ConsumerState<PriceListScreen> {
  String _query = '';

  /// A search field only once the list is long enough to need one.
  static const _searchFrom = 8;

  List<PriceItem> get _stored => ref.read(settingsProvider).value?.priceList ?? const [];

  void _save(List<PriceItem> next) => ref.read(settingsRepositoryProvider).savePriceList(next);

  Future<void> _add() async {
    final list = _stored;
    if (list.length >= kMaxPriceItems) {
      toast(context, 'The price list can have up to $kMaxPriceItems entries');
      return;
    }
    final result = await _PriceSheet.show(context);
    final item = result?.item;
    if (item == null || !mounted) return;
    // The same name again updates its price instead of adding a second line.
    final same = list.indexWhere((i) => _key(i.name) == _key(item.name));
    if (same >= 0) {
      _save([...list]..[same] = item);
      toast(context, 'Updated the price of ${item.name}');
    } else {
      _save([...list, item]);
    }
  }

  Future<void> _edit(_Entry e) async {
    final result = await _PriceSheet.show(context, initial: e.item);
    if (result == null || !mounted) return;
    final list = _stored;
    // Located again by name: the list may have changed while the sheet was open.
    final at = e.index < list.length && _key(list[e.index].name) == _key(e.item.name)
        ? e.index
        : list.indexWhere((i) => _key(i.name) == _key(e.item.name));
    if (at < 0) return;
    if (result.delete) {
      final removed = list[at];
      final repo = ref.read(settingsRepositoryProvider);
      _save([...list]..removeAt(at));
      // Undo puts back the list as it was (works even after leaving this screen).
      toast(context, '${removed.name} removed', actionLabel: 'Undo', onAction: () => repo.savePriceList(list));
    } else if (result.item != null) {
      _save([...list]..[at] = result.item!);
    }
  }

  static String _key(String name) => name.trim().toLowerCase();

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final settings = ref.watch(settingsProvider);
    final count = settings.value?.priceList.length ?? 0;

    return PageScaffold(
      title: 'Price list',
      subtitle: 'Your usual prices, to look up at the counter.',
      large: false,
      fab: FloatingActionButton.extended(
        heroTag: 'price-list-fab',
        onPressed: _add,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add price'),
      ),
      slivers: [
        if (count > _searchFrom)
          PagePad(
            bottom: Space.sm,
            child: SearchField(hint: 'Search the price list', onChanged: (v) => setState(() => _query = v)),
          ),
        AsyncSliver(
          value: settings,
          builder: (s) {
            final q = _key(_query);
            final entries = <_Entry>[
              for (var i = 0; i < s.priceList.length; i++)
                if (q.isEmpty || _key(s.priceList[i].name).contains(q)) (index: i, item: s.priceList[i]),
            ];
            if (entries.isEmpty) {
              return SliverToBoxAdapter(
                child: EmptyState(
                  icon: Icons.sell_outlined,
                  title: q.isEmpty ? 'No prices yet' : 'No match',
                  message: q.isEmpty
                      ? 'Add the frames, lenses and services you sell with their usual price, '
                            'so anyone at the counter can look them up.'
                      : 'Nothing on the price list matches “${_query.trim()}”.',
                ),
              );
            }
            final sections = [
              for (final c in ItemCategory.values)
                if (entries.where((e) => e.item.category == c).toList() case final list when list.isNotEmpty)
                  (category: c, entries: list..sort((a, b) => _key(a.item.name).compareTo(_key(b.item.name)))),
            ];
            return SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: Space.page),
              sliver: SliverList.builder(
                itemCount: sections.length,
                itemBuilder: (_, i) {
                  final s = sections[i];
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionLabel('${s.category.label} · ${s.entries.length}', top: i == 0 ? Space.sm : Space.xl),
                      Group(
                        children: [
                          for (final e in s.entries)
                            GroupRow(
                              title: e.item.name,
                              trailing: Text(
                                e.item.price > 0 ? money(e.item.price) : 'No price',
                                style: context.text.titleSmall?.copyWith(
                                  fontFeatures: tabular,
                                  color: e.item.price > 0 ? t.text : t.textTertiary,
                                ),
                              ),
                              chevron: true,
                              onTap: () => _edit(e),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            );
          },
        ),
      ],
    );
  }
}

/// What the add / edit sheet gives back: the entry to save, or [delete].
typedef _SheetResult = ({PriceItem? item, bool delete});

/// Adds or edits one price: name, kind and price. Editing also offers Delete.
class _PriceSheet extends StatefulWidget {
  const _PriceSheet({this.initial});
  final PriceItem? initial;

  static Future<_SheetResult?> show(BuildContext context, {PriceItem? initial}) => showModalBottomSheet<_SheetResult>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _PriceSheet(initial: initial),
  );

  @override
  State<_PriceSheet> createState() => _PriceSheetState();
}

class _PriceSheetState extends State<_PriceSheet> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _price = TextEditingController(
    text: switch (widget.initial?.price) {
      null || 0 => '',
      final p => p.toStringAsFixed(p % 1 == 0 ? 0 : 2),
    },
  );
  late ItemCategory _category = widget.initial?.category ?? ItemCategory.frame;

  /// Until a kind is picked by hand (or when editing), it follows the name.
  late bool _categoryPicked = widget.initial != null;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Motion.tick();
    final price = double.tryParse(_price.text.trim()) ?? 0;
    Navigator.pop(context, (item: PriceItem(name: name, category: _category, price: price), delete: false));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final editing = widget.initial != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.page, 0, Space.page, MediaQuery.viewInsetsOf(context).bottom + Space.xl),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(editing ? 'Edit price' : 'Add price', style: context.text.titleLarge),
            const SizedBox(height: Space.lg),
            TextField(
              controller: _name,
              autofocus: !editing,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              inputFormatters: [LengthLimitingTextInputFormatter(100)],
              decoration: const InputDecoration(labelText: 'Item *', hintText: 'e.g. Blue-cut lens'),
              onChanged: (v) => setState(() {
                if (!_categoryPicked) _category = guessCategory(v, fallback: _category);
              }),
            ),
            const SizedBox(height: Space.md),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DropdownButtonFormField<ItemCategory>(
                    key: ValueKey(_category),
                    initialValue: _category,
                    // Narrow beside the price: a long kind ("Contact lens") is cut short, not overflowing.
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Kind'),
                    borderRadius: BorderRadius.circular(Radii.md),
                    items: [for (final c in ItemCategory.values) DropdownMenuItem(value: c, child: Text(c.label))],
                    onChanged: (v) => setState(() {
                      _category = v ?? _category;
                      _categoryPicked = true;
                    }),
                  ),
                ),
                const SizedBox(width: Space.md),
                SizedBox(
                  width: 140,
                  child: TextField(
                    controller: _price,
                    autofocus: editing,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                      LengthLimitingTextInputFormatter(11),
                    ],
                    style: const TextStyle(fontFeatures: tabular),
                    decoration: const InputDecoration(labelText: 'Price', prefixText: '₹  '),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Space.xl),
            FilledButton(
              onPressed: _name.text.trim().isEmpty ? null : _submit,
              child: Text(editing ? 'Save' : 'Add to price list'),
            ),
            if (editing) ...[
              const SizedBox(height: Space.sm),
              TextButton(
                onPressed: () => Navigator.pop(context, (item: null, delete: true)),
                child: Text('Remove from price list', style: TextStyle(color: t.danger)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
