import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/format.dart';
import '../../core/motion.dart';
import '../../data/models/bill.dart' show ItemCategory;
import '../../data/models/shop.dart';
import '../../data/providers.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart' show friendlyError, toast;
import '../../widgets/tab_header.dart' show PillButton;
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
    final c = Clarity.of(context);
    final settings = ref.watch(settingsProvider);
    final count = settings.value?.priceList.length ?? 0;

    final q = _key(_query);
    final Widget body = switch (settings) {
      AsyncValue(:final value?) => () {
        final entries = <_Entry>[
          for (var i = 0; i < value.priceList.length; i++)
            if (q.isEmpty || _key(value.priceList[i].name).contains(q)) (index: i, item: value.priceList[i]),
        ];
        if (entries.isEmpty) {
          return Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
              decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
              child: Column(
                children: [
                  IconTile(
                    icon: Icon(Icons.sell_outlined, color: c.paid, size: 22),
                    color: c.field,
                    size: 44,
                  ),
                  const SizedBox(height: 10),
                  Text(q.isEmpty ? 'No prices yet' : 'No match', style: inter(16, c.ink, weight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(
                    q.isEmpty
                        ? 'Add the frames, lenses and services you sell with their usual price, '
                              'so anyone at the counter can look them up.'
                        : 'Nothing on the price list matches “${_query.trim()}”.',
                    textAlign: TextAlign.center,
                    style: inter(14, c.secondary, height: 1.4),
                  ),
                ],
              ),
            ),
          );
        }
        final sections = [
          for (final k in ItemCategory.values)
            if (entries.where((e) => e.item.category == k).toList() case final list when list.isNotEmpty)
              (category: k, entries: list..sort((a, b) => _key(a.item.name).compareTo(_key(b.item.name)))),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < sections.length; i++) ...[
              ClaritySectionLabel(
                '${sections[i].category.label} · ${sections[i].entries.length}',
                top: i == 0 ? 18 : 22,
              ),
              FadeSlideIn(
                index: i,
                child: ClarityGroup(
                  children: [
                    for (final e in sections[i].entries)
                      ClarityRow(
                        title: e.item.name,
                        titleWeight: FontWeight.w500,
                        trailing: Text(
                          e.item.price > 0 ? money(e.item.price) : 'No price',
                          style: inter(
                            16,
                            e.item.price > 0 ? c.ink : c.secondary,
                            weight: e.item.price > 0 ? FontWeight.w600 : FontWeight.w400,
                          ).copyWith(fontFeatures: clarityTabular),
                        ),
                        chevron: true,
                        onTap: () => _edit(e),
                      ),
                  ],
                ),
              ),
            ],
          ],
        );
      }(),
      AsyncValue(:final error?) => Padding(
        padding: const EdgeInsets.only(top: 18),
        child: ClarityNotice(danger: true, text: 'Couldn’t load the price list. ${friendlyError(error)}'),
      ),
      _ => Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Container(
          height: 220,
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
        ),
      ),
    };

    return ClarityPage(
      title: 'Price list',
      actions: [PillButton(label: 'Add price', icon: Icons.add_rounded, onPressed: _add)],
      children: [
        Text('Your usual prices, to look up at the counter.', style: inter(15, c.secondary, height: 1.45)),
        if (count > _searchFrom) ...[
          const SizedBox(height: 14),
          ClaritySearchField(
            hint: 'Search the price list',
            label: 'Search the price list',
            onChanged: (v) => setState(() => _query = v),
          ),
        ],
        body,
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

  static Future<_SheetResult?> show(BuildContext context, {PriceItem? initial}) =>
      showClaritySheet<_SheetResult>(context, (_) => _PriceSheet(initial: initial));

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
    final c = Clarity.of(context);
    final editing = widget.initial != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(editing ? 'Edit price' : 'Add price'),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              autofocus: !editing,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              inputFormatters: [LengthLimitingTextInputFormatter(100)],
              style: inter(17, c.ink),
              decoration: clarityField(context, label: 'Item *').copyWith(hintText: 'e.g. Blue-cut lens'),
              onChanged: (v) => setState(() {
                if (!_categoryPicked) _category = guessCategory(v, fallback: _category);
              }),
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DropdownButtonFormField<ItemCategory>(
                    key: ValueKey(_category),
                    initialValue: _category,
                    // Narrow beside the price: a long kind ("Contact lens") is cut short, not overflowing.
                    isExpanded: true,
                    decoration: clarityField(context, label: 'Kind'),
                    borderRadius: BorderRadius.circular(14),
                    dropdownColor: c.surface,
                    style: inter(17, c.ink),
                    items: [for (final k in ItemCategory.values) DropdownMenuItem(value: k, child: Text(k.label))],
                    onChanged: (v) => setState(() {
                      _category = v ?? _category;
                      _categoryPicked = true;
                    }),
                  ),
                ),
                const SizedBox(width: 10),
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
                    style: inter(17, c.ink).copyWith(fontFeatures: clarityTabular),
                    decoration: clarityField(context, label: 'Price').copyWith(prefixText: '₹  '),
                    onSubmitted: (_) => _submit(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            ClarityButton(
              label: editing ? 'Save' : 'Add to price list',
              onPressed: _name.text.trim().isEmpty ? null : _submit,
            ),
            if (editing) ...[
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.pop(context, (item: null, delete: true)),
                style: TextButton.styleFrom(
                  foregroundColor: c.due,
                  minimumSize: const Size.fromHeight(48),
                  textStyle: inter(16, c.due, weight: FontWeight.w600),
                ),
                child: const Text('Remove from price list'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
