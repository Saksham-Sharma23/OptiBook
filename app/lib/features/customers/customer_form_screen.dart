import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/contact_picker.dart';
import '../../core/motion.dart';
import '../../data/models/customer.dart';
import '../../data/providers.dart';
import '../../data/repositories/repositories.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart' show ClarityAlert, UnsavedChangesGuard, friendlyError, toast;
import '../../widgets/person_fields.dart';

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
  final _dob = TextEditingController();
  final _city = TextEditingController();
  final _address = TextEditingController();
  final _notes = TextEditingController();
  String _gender = '';
  Customer? _existing;
  bool _loading = true;
  bool _saving = false;
  bool _more = false;

  /// Set once initState is over (see [_load]).
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _load();
    _started = true;
  }

  /// Fills the form from the customer the profile page already shows, so it opens
  /// at once; the customer is read only if nothing has it loaded.
  Future<void> _load() async {
    if (widget.customerId != null) {
      final id = widget.customerId!;
      final c = ref.loaded(customerProvider(id)) ?? await ref.read(customerRepositoryProvider).get(id);
      if (!mounted) return;
      if (c != null) {
        _existing = c;
        _name.text = c.name;
        _mobile.text = c.mobile;
        _alt.text = c.altMobile;
        _age.text = c.ageNow?.toString() ?? '';
        _dob.text = c.dob == null ? '' : dobText(c.dob!);
        _city.text = c.city;
        _address.text = c.address;
        _notes.text = c.notes;
        _gender = c.gender;
        _more = c.altMobile.isNotEmpty || c.notes.isNotEmpty;
      }
    }
    if (!mounted) return;
    if (_started) {
      setState(() => _loading = false);
    } else {
      _loading = false; // still in initState: the first frame shows the form
    }
    _initial = _signature();
  }

  /// The form's contents when it opened, to tell whether anything changed since.
  String? _initial;
  String _signature() =>
      [_name, _mobile, _alt, _age, _dob, _city, _address, _notes].map((c) => c.text.trim()).join('|') + _gender;
  bool _hasChanges() => _initial != null && _signature() != _initial;

  @override
  void dispose() {
    for (final c in [_name, _mobile, _alt, _age, _dob, _city, _address, _notes]) {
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
        builder: (ctx) => ClarityAlert(
          title: 'Number already saved',
          message: '$mobile belongs to ${clash.name}. Open their profile instead?',
          action: 'Open profile',
          cancel: 'Save anyway',
        ),
      );
      if (open == null) return;
      if (open && mounted) {
        context.pop(clash);
        return;
      }
    }

    final dob = parseDob(_dob.text);
    final age = dob != null ? ageOn(dob, DateTime.now()) : int.tryParse(_age.text.trim());
    final draft = (_existing ?? Customer(id: '', name: '', mobile: '', createdAt: DateTime.now())).copyWith(
      name: _name.text.trim(),
      mobile: mobile,
      altMobile: _alt.text.trim(),
      age: age,
      clearAge: age == null,
      dob: dob,
      clearDob: dob == null,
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

  /// Fills the mobile (and the name, if empty) from the phone's contacts.
  Future<void> _fromContacts() async {
    try {
      final picked = await pickPhoneContact();
      if (picked == null || !mounted) return;
      if (picked.mobile.length != 10) {
        toast(context, 'That contact’s number isn’t a 10-digit mobile number. Check it below.');
      }
      setState(() {
        _mobile.text = picked.mobile;
        if (_name.text.trim().isEmpty) _name.text = picked.name;
      });
      Motion.tick();
    } on MissingPluginException {
      // An app hot-restarted from a build made before the contact chooser existed.
      if (mounted) toast(context, 'Contacts need a fresh install of the app. Close it and run it again.');
    } on PlatformException {
      if (mounted) toast(context, 'Couldn’t open your contacts on this phone.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final digits = [FilteringTextInputFormatter.digitsOnly];
    const gap = SizedBox(height: 10);
    final page = ClarityInputs(
      child: ClarityPage(
        title: widget.customerId == null ? 'New customer' : 'Edit customer',
        bottom: _loading
            ? null
            : ClarityButton(
                label: widget.customerId == null ? 'Save customer' : 'Save changes',
                busy: _saving,
                onPressed: _saving ? null : _save,
              ),
        children: [
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else
            Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const ClaritySectionLabel('Contact', top: 16),
                  TextFormField(
                    controller: _name,
                    autofocus: widget.customerId == null,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.name],
                    inputFormatters: [LengthLimitingTextInputFormatter(100)],
                    style: inter(17, c.ink),
                    decoration: const InputDecoration(labelText: 'Full name *'),
                    validator: (v) => (v == null || v.trim().length < 2) ? 'Enter the customer’s name' : null,
                  ),
                  gap,
                  TextFormField(
                    controller: _mobile,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.telephoneNumberNational],
                    inputFormatters: [...digits, LengthLimitingTextInputFormatter(10)],
                    style: inter(17, c.ink).copyWith(fontFeatures: clarityTabular),
                    decoration: InputDecoration(
                      labelText: 'Mobile number',
                      prefixText: '+91  ',
                      suffixIcon: canPickContacts
                          ? IconButton(
                              tooltip: 'Pick from contacts',
                              onPressed: _fromContacts,
                              icon: Icon(Icons.contacts_outlined, color: c.accentText),
                            )
                          : null,
                    ),
                    validator: (v) {
                      final d = (v ?? '').trim();
                      return d.isEmpty || d.length == 10
                          ? null
                          : 'A mobile number has 10 digits. Check it, or leave it empty.';
                    },
                  ),
                  const ClaritySectionLabel('About'),
                  DobAgeFields(dob: _dob, age: _age),
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 8),
                    child: Text('Sex', style: inter(14, c.secondary, weight: FontWeight.w600)),
                  ),
                  ClaritySegmented<String>(
                    values: kGenderLabels.keys.toList(),
                    selected: _gender,
                    label: (v) => kGenderLabels[v]!,
                    // Tapping the chosen one again clears it.
                    onChanged: (v) => setState(() => _gender = _gender == v ? '' : v),
                  ),
                  const ClaritySectionLabel('Address'),
                  TextFormField(
                    controller: _address,
                    minLines: 1,
                    maxLines: 3,
                    maxLength: 500,
                    keyboardType: TextInputType.streetAddress,
                    textCapitalization: TextCapitalization.words,
                    style: inter(17, c.ink),
                    decoration: const InputDecoration(
                      labelText: 'Address',
                      hintText: 'House, street, area',
                      counterText: '',
                    ),
                  ),
                  gap,
                  TextFormField(
                    controller: _city,
                    textCapitalization: TextCapitalization.words,
                    inputFormatters: [LengthLimitingTextInputFormatter(60)],
                    style: inter(17, c.ink),
                    decoration: const InputDecoration(labelText: 'City'),
                  ),
                  const SizedBox(height: 16),
                  // Optional details stay folded away until needed.
                  AnimatedSize(
                    duration: Motion.medium,
                    curve: Motion.enter,
                    alignment: Alignment.topCenter,
                    child: _more
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const ClaritySectionLabel('More', top: 10),
                              TextFormField(
                                controller: _alt,
                                keyboardType: TextInputType.phone,
                                inputFormatters: [...digits, LengthLimitingTextInputFormatter(10)],
                                style: inter(17, c.ink).copyWith(fontFeatures: clarityTabular),
                                decoration: const InputDecoration(labelText: 'Alternate mobile'),
                              ),
                              gap,
                              TextFormField(
                                controller: _notes,
                                maxLines: 3,
                                maxLength: 500,
                                textCapitalization: TextCapitalization.sentences,
                                style: inter(17, c.ink),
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
                              style: TextButton.styleFrom(
                                foregroundColor: c.accentText,
                                textStyle: inter(15, c.accentText, weight: FontWeight.w600),
                              ),
                              icon: const Icon(Icons.add_rounded, size: 20),
                              label: const Text('Another mobile and private notes'),
                            ),
                          ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    return UnsavedChangesGuard(hasChanges: _hasChanges, child: page);
  }
}
