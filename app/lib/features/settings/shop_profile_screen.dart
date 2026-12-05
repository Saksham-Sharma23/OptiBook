import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models/shop.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';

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
  String _signature() =>
      [_name, _owner, _phone, _address, _gstin, _billPrefix, _rxPrefix, _footer, ..._terms].map((c) => c.text.trim()).join('|');
  bool _hasChanges() => _initial != null && _signature() != _initial;

  @override
  void initState() {
    super.initState();
    ref.read(settingsRepositoryProvider).get().then((s) {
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
    }).catchError((Object e) {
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

  Future<void> _store() => ref.read(settingsRepositoryProvider).save(_shop!.copyWith(
          name: _name.text.trim(),
          ownerName: _owner.text.trim(),
          phone: _phone.text.trim(),
          address: _address.text.trim(),
          gstin: _gstin.text.trim().toUpperCase(),
          billPrefix: _billPrefix.text.trim().toUpperCase(),
          rxPrefix: _rxPrefix.text.trim().toUpperCase(),
          footer: _footer.text.trim(),
          terms: _terms.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList(),
        ));

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    String? required(String? v) => (v == null || v.trim().isEmpty) ? 'This field is required' : null;
    // Same rules as firebase/firestore.rules (settingsOk), so a save is never rejected later.
    String? prefix(String? v) => required(v) ??
        (RegExp(r'^[A-Z0-9]{1,8}$').hasMatch(v!.trim().toUpperCase()) ? null : 'Letters and numbers only, up to 8');
    String? gstin(String? v) {
      final g = (v ?? '').trim().toUpperCase();
      return g.isEmpty || RegExp(r'^[0-9A-Z]{15}$').hasMatch(g) ? null : 'A GSTIN has 15 letters and numbers';
    }
    List<TextInputFormatter> max(int n) => [LengthLimitingTextInputFormatter(n)];
    const gap = SizedBox(height: Space.md);

    final page = PageScaffold(
      title: 'Shop details',
      large: false,
      bottomBar: BottomActionBar(
        child: FilledButton(
          onPressed: _shop == null || _saving ? null : _save,
          child: _saving
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Save'),
        ),
      ),
      slivers: [
        if (_shop == null)
          SliverToBoxAdapter(
            child: _loadError != null
                ? EmptyState(icon: Icons.error_outline, title: 'Couldn’t load the shop details', message: friendlyError(_loadError!))
                : const ListSkeleton(rows: 4),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Space.page),
            sliver: SliverToBoxAdapter(
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionLabel('Printed on bills', top: 0),
                    TextFormField(controller: _name, validator: required, inputFormatters: max(100), decoration: const InputDecoration(labelText: 'Shop name *')),
                    gap,
                    TextFormField(controller: _owner, inputFormatters: max(100), decoration: const InputDecoration(labelText: 'Owner name')),
                    gap,
                    TextFormField(controller: _phone, keyboardType: TextInputType.phone, inputFormatters: max(15), decoration: const InputDecoration(labelText: 'Phone')),
                    gap,
                    TextFormField(controller: _address, maxLines: 2, inputFormatters: max(500), decoration: const InputDecoration(labelText: 'Address')),
                    gap,
                    TextFormField(
                      controller: _gstin,
                      textCapitalization: TextCapitalization.characters,
                      inputFormatters: max(15),
                      validator: gstin,
                      decoration: const InputDecoration(labelText: 'GSTIN', helperText: 'Optional'),
                    ),
                    gap,
                    TextFormField(controller: _footer, inputFormatters: max(200), decoration: const InputDecoration(labelText: 'Closing line', hintText: 'Thank you! Visit again.')),
                    const SectionLabel('Numbering'),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _billPrefix,
                            validator: prefix,
                            inputFormatters: max(8),
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(labelText: 'Bill prefix', helperText: 'e.g. INV-0001'),
                          ),
                        ),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: TextFormField(
                            controller: _rxPrefix,
                            validator: prefix,
                            inputFormatters: max(8),
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(labelText: 'Rx prefix', helperText: 'e.g. RX-0001'),
                          ),
                        ),
                      ],
                    ),
                    SectionLabel(
                      'Terms and conditions',
                      trailing: TextButton(
                        onPressed: _terms.length >= 10 ? null : () => setState(() => _terms.add(TextEditingController())),
                        child: const Text('Add'),
                      ),
                    ),
                    for (var i = 0; i < _terms.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.md),
                        child: TextField(
                          controller: _terms[i],
                          maxLines: null,
                          inputFormatters: max(300),
                          decoration: InputDecoration(
                            labelText: 'Term ${i + 1}',
                            suffixIcon: IconButton(
                              tooltip: 'Remove term',
                              onPressed: () => setState(() => _terms.removeAt(i).dispose()),
                              icon: Icon(Icons.close_rounded, color: t.textTertiary),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
    return UnsavedChangesGuard(hasChanges: _hasChanges, child: page);
  }
}
