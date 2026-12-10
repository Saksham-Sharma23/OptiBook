import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/motion.dart';
import '../../data/models/shop.dart';
import '../../data/providers.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart' show UnsavedChangesGuard, friendlyError, toast;

class ShopProfileScreen extends ConsumerStatefulWidget {
  const ShopProfileScreen({super.key});

  @override
  ConsumerState<ShopProfileScreen> createState() => _ShopProfileScreenState();
}

class _ShopProfileScreenState extends ConsumerState<ShopProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _owner = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _gstin = TextEditingController();
  final _billPrefix = TextEditingController();
  final _rxPrefix = TextEditingController();
  final _footer = TextEditingController();
  List<TextEditingController> _terms = [];
  ShopSettings? _shop;
  Object? _loadError;
  bool _saving = false;

  /// The form's contents when it opened, to tell whether anything changed since.
  String? _initial;
  String _signature() => [
    _name,
    _owner,
    _phone,
    _address,
    _gstin,
    _billPrefix,
    _rxPrefix,
    _footer,
    ..._terms,
  ].map((c) => c.text.trim()).join('|');
  bool _hasChanges() => _initial != null && _signature() != _initial;

  @override
  void initState() {
    super.initState();
    ref
        .read(settingsRepositoryProvider)
        .get()
        .then((s) {
          if (!mounted) return;
          setState(() {
            _shop = s;
            _name.text = s.name;
            _owner.text = s.ownerName;
            _phone.text = s.phone;
            _address.text = s.address;
            _gstin.text = s.gstin;
            _billPrefix.text = s.billPrefix;
            _rxPrefix.text = s.rxPrefix;
            _footer.text = s.footer;
            _terms = [for (final t in s.terms) TextEditingController(text: t)];
          });
          _initial = _signature();
        })
        .catchError((Object e) {
          if (mounted) setState(() => _loadError = e);
        });
  }

  @override
  void dispose() {
    for (final c in [_name, _owner, _phone, _address, _gstin, _billPrefix, _rxPrefix, _footer, ..._terms]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await _store();
      if (!mounted) return;
      Motion.confirm();
      toast(context, 'Shop details saved');
      context.pop();
    } catch (e) {
      if (mounted) toast(context, 'Couldn’t save the shop details. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _store() => ref
      .read(settingsRepositoryProvider)
      .save(
        _shop!.copyWith(
          name: _name.text.trim(),
          ownerName: _owner.text.trim(),
          phone: _phone.text.trim(),
          address: _address.text.trim(),
          gstin: _gstin.text.trim().toUpperCase(),
          billPrefix: _billPrefix.text.trim().toUpperCase(),
          rxPrefix: _rxPrefix.text.trim().toUpperCase(),
          footer: _footer.text.trim(),
          terms: _terms.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList(),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    String? required(String? v) => (v == null || v.trim().isEmpty) ? 'This field is required' : null;
    // Same rules as firebase/firestore.rules (settingsOk), so a save is never rejected later.
    String? prefix(String? v) =>
        required(v) ??
        (RegExp(r'^[A-Z0-9]{1,8}$').hasMatch(v!.trim().toUpperCase()) ? null : 'Letters and numbers only, up to 8');
    String? gstin(String? v) {
      final g = (v ?? '').trim().toUpperCase();
      return g.isEmpty || RegExp(r'^[0-9A-Z]{15}$').hasMatch(g) ? null : 'A GSTIN has 15 letters and numbers';
    }

    List<TextInputFormatter> max(int n) => [LengthLimitingTextInputFormatter(n)];

    final page = ClarityPage(
      leading: TopBarButton(label: 'Cancel', onPressed: () => Navigator.maybePop(context)),
      actions: [TopBarButton(label: 'Save', bold: true, busy: _saving, onPressed: _shop == null ? null : _save)],
      title: 'Shop details',
      children: [
        if (_shop == null)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: _loadError != null
                ? ClarityNotice(danger: true, text: 'Couldn’t load the shop details. ${friendlyError(_loadError!)}')
                : Container(
                    height: 260,
                    decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
                  ),
          )
        else
          Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ClaritySectionLabel('Printed on bills', top: 16),
                ClarityGroup(
                  children: [
                    ClarityFormField(
                      label: 'Shop name',
                      controller: _name,
                      validator: required,
                      inputFormatters: max(100),
                      textCapitalization: TextCapitalization.words,
                    ),
                    ClarityFormField(
                      label: 'Owner name',
                      controller: _owner,
                      inputFormatters: max(100),
                      textCapitalization: TextCapitalization.words,
                    ),
                    ClarityFormField(
                      label: 'Phone',
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      inputFormatters: max(15),
                      tabular: true,
                    ),
                    ClarityFormField(
                      label: 'Address',
                      controller: _address,
                      maxLines: 3,
                      inputFormatters: max(500),
                      textCapitalization: TextCapitalization.sentences,
                    ),
                    ClarityFormField(
                      label: 'GSTIN',
                      hint: 'Optional',
                      controller: _gstin,
                      validator: gstin,
                      inputFormatters: max(15),
                      textCapitalization: TextCapitalization.characters,
                    ),
                  ],
                ),
                const ClaritySectionLabel('At the end of every bill', top: 22),
                ClarityGroup(
                  children: [
                    ClarityFormField(
                      label: 'Closing line',
                      hint: 'Thank you! Visit again.',
                      controller: _footer,
                      inputFormatters: max(200),
                      textCapitalization: TextCapitalization.sentences,
                    ),
                  ],
                ),
                const ClaritySectionLabel('Numbering', top: 22),
                ClarityGroup(
                  children: [
                    ClarityFormField(
                      label: 'Bill prefix',
                      helper:
                          'Bills read ${_billPrefix.text.trim().isEmpty ? 'INV' : _billPrefix.text.trim().toUpperCase()}-0001',
                      controller: _billPrefix,
                      validator: prefix,
                      inputFormatters: max(8),
                      textCapitalization: TextCapitalization.characters,
                      onChanged: (_) => setState(() {}),
                    ),
                    ClarityFormField(
                      label: 'Rx prefix',
                      helper:
                          'Prescriptions read ${_rxPrefix.text.trim().isEmpty ? 'RX' : _rxPrefix.text.trim().toUpperCase()}-0001',
                      controller: _rxPrefix,
                      validator: prefix,
                      inputFormatters: max(8),
                      textCapitalization: TextCapitalization.characters,
                      onChanged: (_) => setState(() {}),
                    ),
                  ],
                ),
                ClaritySectionLabel(
                  'Terms and conditions',
                  top: 22,
                  trailing: TextButton(
                    onPressed: _terms.length >= 10 ? null : () => setState(() => _terms.add(TextEditingController())),
                    style: TextButton.styleFrom(
                      foregroundColor: c.accentText,
                      minimumSize: const Size(0, 32),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: inter(15, c.accentText, weight: FontWeight.w600),
                    ),
                    child: const Text('Add'),
                  ),
                ),
                if (_terms.isEmpty)
                  const ClarityFootnote('No terms yet. Tap Add to print one on every bill.')
                else
                  ClarityGroup(
                    children: [
                      for (var i = 0; i < _terms.length; i++)
                        ClarityFormField(
                          key: ObjectKey(_terms[i]),
                          label: 'Term ${i + 1}',
                          controller: _terms[i],
                          maxLines: null,
                          inputFormatters: max(300),
                          textCapitalization: TextCapitalization.sentences,
                          suffix: IconButton(
                            tooltip: 'Remove term',
                            onPressed: () => setState(() => _terms.removeAt(i).dispose()),
                            icon: Icon(Icons.close_rounded, size: 20, color: c.secondary),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
    return UnsavedChangesGuard(hasChanges: _hasChanges, child: page);
  }
}
