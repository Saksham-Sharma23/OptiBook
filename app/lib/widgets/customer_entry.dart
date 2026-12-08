import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/contact_picker.dart';
import '../core/format.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../data/models/customer.dart';
import '../data/providers.dart';
import '../data/repositories/repositories.dart';
import 'common.dart';
import 'customer_picker.dart';
import 'person_fields.dart';

/// The customer part of the new-bill and new-prescription forms. A new customer's
/// details (name, phone, date of birth or age, sex, address and city) are typed
/// right here, as on the shop's order slip (no separate customer screen).
/// A saved customer is linked instead: suggested while the name or the phone
/// number is typed, or found with "Search saved customers". Only the name is required.
class CustomerEntryController extends ChangeNotifier {
  CustomerEntryController() {
    for (final c in _fields) {
      c.addListener(notifyListeners);
    }
  }

  final name = TextEditingController();
  final mobile = TextEditingController();
  final city = TextEditingController();
  final age = TextEditingController();
  final dob = TextEditingController();
  final address = TextEditingController();

  List<TextEditingController> get _fields => [name, mobile, dob, age, address, city];

  /// 'M', 'F', 'O', or '' when not given.
  String get gender => _gender;
  String _gender = '';
  set gender(String v) {
    _gender = v;
    notifyListeners();
  }

  Customer? _linked;

  /// The saved customer this form is for, or null while a new one is being typed.
  Customer? get linked => _linked;

  void link(Customer c) {
    _linked = c;
    notifyListeners();
  }

  /// Links customer [id] without waiting: [known] if the app has the record loaded,
  /// otherwise a stand-in with the [name] and [mobile] the order or prescription
  /// already carries, replaced by the full record once [load] brings it.
  void linkSoon({
    required String id,
    required String name,
    required String mobile,
    Customer? known,
    required Future<Customer?> Function() load,
  }) {
    if (known != null) return link(known);
    link(Customer(id: id, name: name, mobile: mobile, createdAt: DateTime.fromMillisecondsSinceEpoch(0)));
    load().then((c) {
      // Only if the form still shows this customer (not changed meanwhile).
      if (!_disposed && c != null && _linked?.id == c.id) link(c);
    }, onError: (Object _) {});
  }

  bool _disposed = false;

  /// Back to typing a new customer, with empty fields.
  void unlink() {
    _linked = null;
    _gender = '';
    for (final c in _fields) {
      c.clear();
    }
    notifyListeners();
  }

  String get mobileDigits => mobile.text.replaceAll(RegExp(r'\D'), '');

  /// Why the form can't be saved yet, or null when the customer part is complete.
  String? get problem {
    if (_linked != null) return null;
    if (name.text.trim().length < 2) return 'Enter the customer’s name';
    final digits = mobileDigits;
    if (digits.isNotEmpty && digits.length != 10) return 'A mobile number has 10 digits. Check it, or leave it empty.';
    if (dobProblem(dob.text) != null) return 'Check the date of birth. Type it as DD/MM/YYYY, or leave it empty.';
    final a = int.tryParse(age.text.trim());
    if (a != null && a > 120) return 'Check the customer’s age';
    return null;
  }

  /// The customer as currently shown: the linked one, or a not-yet-saved new one (id '').
  Customer get current {
    final linked = _linked;
    if (linked != null) return linked;
    final born = parseDob(dob.text);
    return Customer(
      id: '',
      name: name.text.trim(),
      mobile: mobileDigits,
      dob: born,
      age: born != null ? ageOn(born, DateTime.now()) : int.tryParse(age.text.trim()),
      gender: _gender,
      address: address.text.trim(),
      city: city.text.trim(),
      createdAt: DateTime.now(),
    );
  }

  /// For "unsaved changes" checks.
  String get signature => _linked?.id ?? [..._fields.map((c) => c.text.trim()), _gender].join('|');

  /// Saves a new customer (or returns the linked one). Call when the form is saved.
  Future<Customer> saveIfNew(CustomerRepository repo) async {
    final existing = _linked;
    if (existing != null) return existing;
    final saved = await repo.save(current);
    _linked = saved;
    return saved;
  }

  @override
  void dispose() {
    _disposed = true;
    for (final c in _fields) {
      c.dispose();
    }
    super.dispose();
  }
}

class CustomerEntry extends ConsumerStatefulWidget {
  const CustomerEntry({super.key, required this.controller, this.footer});
  final CustomerEntryController controller;

  /// Extra rows under the customer (e.g. the test date), inside the same card.
  final List<Widget>? footer;

  @override
  ConsumerState<CustomerEntry> createState() => _CustomerEntryState();
}

class _CustomerEntryState extends ConsumerState<CustomerEntry> {
  final _debounce = Debouncer();
  final _sticky = StickyValue<List<Customer>>();

  /// What saved customers are looked up by: the phone digits, else the name.
  String _lookup = '';

  /// True while [_lookup] is the phone number (suggestions sit under the phone field).
  bool _byPhone = false;


  CustomerEntryController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_changed);
  }

  @override
  void didUpdateWidget(covariant CustomerEntry old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
  }

  @override
  void dispose() {
    _c.removeListener(_changed);
    _debounce.dispose();
    super.dispose();
  }

  void _changed() {
    final digits = _c.mobileDigits;
    final name = _c.name.text.trim();
    // A number is the most precise match, so it wins once 4 digits are typed;
    // otherwise saved customers are suggested by name (from 2 letters).
    final byPhone = digits.length >= 4;
    final next = _c.linked != null ? '' : (byPhone ? digits : (name.length >= 2 ? name : ''));
    if (next != _lookup) {
      _debounce(() {
        if (mounted) {
          setState(() {
            _lookup = next;
            _byPhone = byPhone;
          });
        }
      });
    }
    if (mounted) setState(() {});
  }

  Future<void> _fromContacts() async {
    try {
      final picked = await pickPhoneContact();
      if (picked == null || !mounted) return;
      if (picked.mobile.length != 10) {
        toast(context, 'That contact’s number isn’t a 10-digit mobile number. Check it below.');
      }
      _c.mobile.text = picked.mobile;
      if (_c.name.text.trim().isEmpty) _c.name.text = picked.name;
      Motion.tick();
    } on MissingPluginException {
      // An app hot-restarted from a build made before the contact chooser existed.
      if (mounted) toast(context, 'Contacts need a fresh install of the app. Close it and run it again.');
    } on PlatformException {
      if (mounted) toast(context, 'Couldn’t open your contacts on this phone.');
    }
  }

  Future<void> _search() async {
    final c = await pickCustomer(context);
    if (c != null) _use(c);
  }

  void _use(Customer c) {
    Motion.confirm();
    FocusScope.of(context).unfocus();
    _c.link(c);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final linked = _c.linked;
    final footer = widget.footer ?? const <Widget>[];

    if (linked != null) {
      final meta = [
        if (linked.mobile.isNotEmpty) linked.mobile,
        if (linked.ageNow != null) '${linked.ageNow} yrs',
        if (linked.gender.isNotEmpty) linked.genderLabel,
        if (linked.city.isNotEmpty) linked.city,
      ].join('  ·  ');
      return Group(
        children: [
          GroupRow(
            leading: Avatar(linked.initials),
            title: linked.name,
            subtitle: meta.isEmpty ? null : meta,
            trailing: TextButton(onPressed: _c.unlink, child: const Text('Change')),
          ),
          ...footer,
        ],
      );
    }

    final digits = [FilteringTextInputFormatter.digitsOnly];
    final matches = _lookup.isEmpty ? const <Customer>[] : _matches(ref.watch(customerSuggestionsProvider(_lookup)));
    final exact = _c.mobileDigits.length == 10 && matches.any((m) => m.mobile == _c.mobileDigits);
    final suggestions = matches.isEmpty
        ? const <Widget>[]
        : [const SizedBox(height: Space.sm), _Suggestions(matches: matches, exact: exact, onUse: _use)];

    return Group(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, Space.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _c.name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                inputFormatters: [LengthLimitingTextInputFormatter(100)],
                decoration: const InputDecoration(labelText: 'Customer name *', prefixIcon: Icon(Icons.person_outline_rounded)),
              ),
              if (!_byPhone) ...suggestions,
              const SizedBox(height: Space.md),
              TextField(
                controller: _c.mobile,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                inputFormatters: [...digits, LengthLimitingTextInputFormatter(10)],
                style: const TextStyle(fontFeatures: tabular),
                decoration: InputDecoration(
                  labelText: 'Mobile number',
                  prefixIcon: const Icon(Icons.phone_outlined),
                  prefixText: '+91  ',
                  suffixIcon: canPickContacts
                      ? IconButton(
                          tooltip: 'Pick from contacts',
                          onPressed: _fromContacts,
                          icon: Icon(Icons.contacts_outlined, color: t.accent),
                        )
                      : null,
                ),
              ),
              if (_byPhone) ...suggestions,
              // All shown, none required: only the name is needed to save.
              ..._details(),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _search,
                  icon: const Icon(Icons.person_search_outlined, size: 20),
                  label: const Text('Search saved customers'),
                ),
              ),
            ],
          ),
        ),
        ...footer,
      ],
    );
  }

  /// Date of birth and age, sex, address and city: all optional.
  List<Widget> _details() {
    return [
      const SizedBox(height: Space.md),
      DobAgeFields(dob: _c.dob, age: _c.age, icons: true),
      const SizedBox(height: Space.md),
      SexField(value: _c.gender, onChanged: (v) => _c.gender = v),
      const SizedBox(height: Space.md),
      TextField(
        controller: _c.address,
        minLines: 1,
        maxLines: 3,
        keyboardType: TextInputType.streetAddress,
        textCapitalization: TextCapitalization.words,
        inputFormatters: [LengthLimitingTextInputFormatter(500)],
        decoration: const InputDecoration(
          labelText: 'Address',
          hintText: 'House, street, area',
          prefixIcon: Icon(Icons.home_outlined),
        ),
      ),
      const SizedBox(height: Space.md),
      TextField(
        controller: _c.city,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        inputFormatters: [LengthLimitingTextInputFormatter(60)],
        decoration: const InputDecoration(labelText: 'City', prefixIcon: Icon(Icons.location_on_outlined)),
      ),
      const SizedBox(height: Space.xs),
    ];
  }

  /// Saved customers matching what's typed: by phone prefix, or by name.
  List<Customer> _matches(AsyncValue<List<Customer>> value) {
    final list = _sticky.keep(value).value ?? const <Customer>[];
    final digits = _c.mobileDigits;
    final shown = _byPhone ? list.where((c) => c.mobile.startsWith(digits)) : list;
    return shown.take(3).toList();
  }
}

/// "Already saved" matches under the phone field, each with a Use button.
class _Suggestions extends StatelessWidget {
  const _Suggestions({required this.matches, required this.exact, required this.onUse});
  final List<Customer> matches;
  final bool exact;
  final ValueChanged<Customer> onUse;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      decoration: BoxDecoration(color: t.accentSoft, borderRadius: BorderRadius.circular(Radii.md)),
      padding: const EdgeInsets.fromLTRB(Space.md, Space.sm, Space.xs, Space.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            exact ? 'This number is already saved' : 'Saved customers',
            style: context.text.labelMedium?.copyWith(color: t.accent, fontWeight: FontWeight.w600),
          ),
          for (final c in matches)
            Row(
              children: [
                Expanded(
                  child: Text(
                    [c.name, if (c.mobile.isNotEmpty) c.mobile, if (c.city.isNotEmpty) c.city].join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.text.bodyMedium?.copyWith(color: t.text, fontFeatures: tabular),
                  ),
                ),
                TextButton(onPressed: () => onUse(c), child: const Text('Use')),
              ],
            ),
          if (exact)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs, right: Space.sm),
              child: Text('Someone else on this number? Just carry on and save.',
                  style: context.text.bodySmall),
            ),
        ],
      ),
    );
  }
}

/// "RX-0007 · 28 Nov 2026" for a form's header, before the record is saved.
String formHeader(String? number, DateTime date) =>
    '${number ?? 'Number given on save'}  ·  ${formatDate(date)}';

/// Before saving a newly typed customer: if their mobile number is already saved,
/// ask whether it's the same person. Links the saved customer if so. Returns false
/// if the person backs out. Never blocks saving offline (the check is skipped).
Future<bool> confirmNewCustomer(BuildContext context, CustomerEntryController entry, CustomerRepository repo) async {
  // Without a number there's nothing reliable to match on; name matches were
  // already offered while typing.
  if (entry.linked != null || entry.mobileDigits.length != 10) return true;
  Customer? saved;
  try {
    saved = await repo.findByMobile(entry.mobileDigits).timeout(const Duration(seconds: 4));
  } catch (_) {
    return true;
  }
  if (saved == null || !context.mounted) return true;
  final same = saved;
  final choice = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Number already saved'),
      content: Text('${entry.mobileDigits} is saved as ${same.name}${same.city.isEmpty ? '' : ', ${same.city}'}. '
          'Is this the same person?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No, new customer')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Yes, use ${same.name.split(' ').first}')),
      ],
    ),
  );
  if (choice == null) return false;
  if (choice) entry.link(same);
  return true;
}
