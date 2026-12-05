import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models/customer.dart';
import '../../data/providers.dart';
import '../../data/repositories/repositories.dart';
import '../../widgets/common.dart';

/// Create (customerId == null) or edit a customer. Pops with the saved [Customer].
class CustomerFormScreen extends ConsumerStatefulWidget {
  const CustomerFormScreen({super.key, this.customerId});
  final String? customerId;

  @override
  ConsumerState<CustomerFormScreen> createState() => _CustomerFormScreenState();
}

class _CustomerFormScreenState extends ConsumerState<CustomerFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _alt = TextEditingController();
  final _age = TextEditingController();
  final _city = TextEditingController();
  final _address = TextEditingController();
  final _notes = TextEditingController();
  String _gender = '';
  Customer? _existing;
  bool _loading = true;
  bool _saving = false;
  bool _more = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.customerId != null) {
      final c = await ref.read(customerRepositoryProvider).get(widget.customerId!);
      if (c != null) {
        _existing = c;
        _name.text = c.name;
        _mobile.text = c.mobile;
        _alt.text = c.altMobile;
        _age.text = c.age?.toString() ?? '';
        _city.text = c.city;
        _address.text = c.address;
        _notes.text = c.notes;
        _gender = c.gender;
        _more = c.altMobile.isNotEmpty || c.address.isNotEmpty || c.notes.isNotEmpty;
      }
    }
    if (!mounted) return;
    setState(() => _loading = false);
    _initial = _signature();
  }

  /// The form's contents when it opened, to tell whether anything changed since.
  String? _initial;
  String _signature() => [_name, _mobile, _alt, _age, _city, _address, _notes].map((c) => c.text.trim()).join('|') + _gender;
  bool _hasChanges() => _initial != null && _signature() != _initial;

  @override
  void dispose() {
    for (final c in [_name, _mobile, _alt, _age, _city, _address, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final repo = ref.read(customerRepositoryProvider);
    final mobile = _mobile.text.trim();
    setState(() => _saving = true);
    try {
      await _checkAndSave(repo, mobile);
    } catch (e) {
      if (mounted) toast(context, 'Couldn’t save the customer. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _checkAndSave(CustomerRepository repo, String mobile) async {
    final clash = mobile.isEmpty ? null : await repo.findByMobile(mobile);
    if (clash != null && clash.id != _existing?.id && mounted) {
      final open = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Number already saved'),
          content: Text('$mobile belongs to ${clash.name}. Open their profile instead?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Save anyway')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Open profile')),
          ],
        ),
      );
      if (open == null) return;
      if (open && mounted) {
        context.pop(clash);
        return;
      }
    }

    final age = int.tryParse(_age.text.trim());
    final draft = (_existing ?? Customer(id: '', name: '', mobile: '', createdAt: DateTime.now())).copyWith(
      name: _name.text.trim(),
      mobile: mobile,
      altMobile: _alt.text.trim(),
      age: age,
      clearAge: age == null,
      gender: _gender,
      city: _city.text.trim(),
      address: _address.text.trim(),
      notes: _notes.text.trim(),
    );
    final saved = await repo.save(draft);
    if (!mounted) return;
    Motion.confirm();
    toast(context, _existing == null ? '${saved.name} added' : 'Changes saved');
    context.pop(saved);
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    final page = PageScaffold(
      title: widget.customerId == null ? 'New customer' : 'Edit customer',
      large: false,
      bottomBar: _loading
          ? null
          : BottomActionBar(
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(widget.customerId == null ? 'Save customer' : 'Save changes'),
              ),
            ),
      slivers: [
        if (_loading)
          const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator(strokeWidth: 2))))
        else
          PagePad(
            top: Space.sm, // room for the first field's floating label
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _name,
                    autofocus: widget.customerId == null,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.name],
                    inputFormatters: [LengthLimitingTextInputFormatter(100)],
                    decoration: const InputDecoration(labelText: 'Full name *'),
                    validator: (v) => (v == null || v.trim().length < 2) ? 'Enter the customer’s name' : null,
                  ),
                  const SizedBox(height: Space.md),
                  TextFormField(
                    controller: _mobile,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.telephoneNumberNational],
                    inputFormatters: [...digits, LengthLimitingTextInputFormatter(10)],
                    style: const TextStyle(fontFeatures: tabular),
                    decoration: const InputDecoration(labelText: 'Mobile number', prefixText: '+91  '),
                    validator: (v) {
                      final d = (v ?? '').trim();
                      return d.isEmpty || d.length == 10 ? null : 'A mobile number has 10 digits. Check it, or leave it empty.';
                    },
                  ),
                  const SizedBox(height: Space.md),
                  Row(
                    children: [
                      SizedBox(
                        width: 110,
                        child: TextFormField(
                          controller: _age,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.next,
                          inputFormatters: [...digits, LengthLimitingTextInputFormatter(3)],
                          decoration: const InputDecoration(labelText: 'Age'),
                          validator: (v) => (int.tryParse(v ?? '') ?? 0) > 120 ? 'Check the age' : null,
                        ),
                      ),
                      const SizedBox(width: Space.md),
                      Expanded(
                        child: TextFormField(
                          controller: _city,
                          textCapitalization: TextCapitalization.words,
                          inputFormatters: [LengthLimitingTextInputFormatter(60)],
                          decoration: const InputDecoration(labelText: 'City'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.lg),
                  const FieldLabel('Gender'),
                  Segmented<String>(
                    values: const ['M', 'F', 'O'],
                    selected: _gender,
                    label: (v) => {'M': 'Male', 'F': 'Female', 'O': 'Other'}[v]!,
                    onChanged: (v) => setState(() => _gender = _gender == v ? '' : v),
                  ),
                  const SizedBox(height: Space.lg),
                  // Optional details stay folded away until needed.
                  AnimatedSize(
                    duration: Motion.medium,
                    curve: Motion.enter,
                    alignment: Alignment.topCenter,
                    child: _more
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TextFormField(
                                controller: _alt,
                                keyboardType: TextInputType.phone,
                                inputFormatters: [...digits, LengthLimitingTextInputFormatter(10)],
                                decoration: const InputDecoration(labelText: 'Alternate mobile'),
                              ),
                              const SizedBox(height: Space.md),
                              TextFormField(
                                controller: _address,
                                maxLines: 2,
                                maxLength: 500,
                                textCapitalization: TextCapitalization.sentences,
                                decoration: const InputDecoration(labelText: 'Address', counterText: ''),
                              ),
                              const SizedBox(height: Space.md),
                              TextFormField(
                                controller: _notes,
                                maxLines: 3,
                                maxLength: 500,
                                textCapitalization: TextCapitalization.sentences,
                                decoration: const InputDecoration(
                                  labelText: 'Private notes',
                                  helperText: 'Only visible to you, e.g. prefers thin lenses',
                                ),
                              ),
                            ],
                          )
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: () => setState(() => _more = true),
                              icon: const Icon(Icons.add_rounded, size: 20),
                              label: const Text('Address, notes and more'),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
    return UnsavedChangesGuard(hasChanges: _hasChanges, child: page);
  }
}
