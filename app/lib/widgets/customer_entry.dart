import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clarity.dart';
import 'clarity_page.dart' show CardInputs;
import '../core/contact_picker.dart';
import '../core/format.dart';
import '../core/motion.dart';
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
  const CustomerEntry({
    super.key,
    required this.controller,
    this.footer,
    this.label,
    this.labelTop = 26,
    this.rows = const [],
  });
  final CustomerEntryController controller;

  /// More rows in the customer's card, under the name and mobile (e.g. the
  /// order's amount). Shown whether the customer is typed or picked.
  final List<Widget> rows;

  /// The section heading above it, e.g. "Customer", with "Search saved" beside it.
  final String? label;
  final double labelTop;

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

  /// What the card shows from the controller, besides the text fields (which draw
  /// themselves): it's rebuilt only when this changes, not on every key press.
  Object? _shown;
  Object _view() => (_c.linked, _c.mobileDigits, _hasDetails, _c.gender);

  @override
  void initState() {
    super.initState();
    _shown = _view();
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
    final view = _view();
    if (view != _shown) {
      _shown = view;
      if (mounted) setState(() {});
    }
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

  /// The optional details (date of birth, age, sex, address, city) are folded
  /// away until wanted; they open by themselves when any of them is filled in.
  bool _detailsOpen = false;

  bool get _hasDetails =>
      _c.dob.text.trim().isNotEmpty ||
      _c.age.text.trim().isNotEmpty ||
      _c.gender.isNotEmpty ||
      _c.address.text.trim().isNotEmpty ||
      _c.city.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final linked = _c.linked;
    final footer = widget.footer ?? const <Widget>[];
    // Rows like the test date sit in their own card under the customer.
    final footerCard = footer.isEmpty ? const <Widget>[] : [const SizedBox(height: 10), ClarityGroup(children: footer)];

    Widget heading({bool search = false}) => widget.label == null
        ? const SizedBox.shrink()
        : ClaritySectionLabel(
            widget.label!,
            top: widget.labelTop,
            trailing: !search
                ? null
                : TextButton.icon(
                    onPressed: _search,
                    style: TextButton.styleFrom(
                      foregroundColor: c.accentText,
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: inter(14, c.accentText, weight: FontWeight.w600),
                    ),
                    icon: const Icon(Icons.search_rounded, size: 18),
                    label: const Text('Search saved'),
                  ),
          );

    if (linked != null) {
      final meta = [
        if (linked.mobile.isNotEmpty) linked.mobile,
        if (linked.ageNow != null) '${linked.ageNow} yrs',
        if (linked.gender.isNotEmpty) linked.genderLabel,
        if (linked.city.isNotEmpty) linked.city,
      ].join(' · ');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading(),
          ClarityGroup(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                child: Row(
                  children: [
                    InitialsAvatar(name: linked.name, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            linked.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: inter(16, c.ink, weight: FontWeight.w500),
                          ),
                          if (meta.isNotEmpty)
                            Text(
                              meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: inter(13.5, c.secondary).copyWith(fontFeatures: clarityTabular),
                            ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: _c.unlink,
                      style: TextButton.styleFrom(textStyle: inter(15, c.accentText, weight: FontWeight.w600)),
                      child: const Text('Change'),
                    ),
                  ],
                ),
              ),
              ...widget.rows,
            ],
          ),
          ...footerCard,
        ],
      );
    }

    final digits = [FilteringTextInputFormatter.digitsOnly];
    final matches = _lookup.isEmpty ? const <Customer>[] : _matches(ref.watch(customerSuggestionsProvider(_lookup)));
    final exact = _c.mobileDigits.length == 10 && matches.any((m) => m.mobile == _c.mobileDigits);
    final open = _detailsOpen || _hasDetails;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading(search: true),
        CardInputs(
          child: ClarityGroup(
            children: [
              TextField(
                controller: _c.name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.name],
                inputFormatters: [LengthLimitingTextInputFormatter(100)],
                style: inter(16, c.ink, weight: FontWeight.w500),
                decoration: const InputDecoration(labelText: 'Customer name *'),
              ),
              TextField(
                controller: _c.mobile,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                inputFormatters: [...digits, LengthLimitingTextInputFormatter(10)],
                style: inter(16, c.ink).copyWith(fontFeatures: clarityTabular),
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
              ),
              ...widget.rows,
              // Optional, so folded away: only the name is needed to save.
              InkWell(
                onTap: _hasDetails ? null : () => setState(() => _detailsOpen = !_detailsOpen),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
                  child: Row(
                    children: [
                      Expanded(child: Text('Age, sex and address', style: inter(16, c.ink))),
                      if (!open) Text('Optional', style: inter(15, c.secondary)),
                      const SizedBox(width: 6),
                      AnimatedRotation(
                        turns: open ? 0.5 : 0,
                        duration: Motion.fast,
                        child: Icon(
                          Icons.expand_more_rounded,
                          size: 22,
                          color: c.secondary.withValues(alpha: _hasDetails ? 0.3 : 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (open) ...[
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: DobAgeFields(dob: _c.dob, age: _c.age, icons: true),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                  child: Row(
                    children: [
                      SizedBox(width: 56, child: Text('Sex', style: inter(16, c.secondary))),
                      Expanded(
                        child: ClaritySegmented<String>(
                          values: kGenderLabels.keys.toList(),
                          selected: _c.gender,
                          label: (v) => kGenderLabels[v]!,
                          // Tapping the chosen one again clears it.
                          onChanged: (v) => _c.gender = _c.gender == v ? '' : v,
                        ),
                      ),
                    ],
                  ),
                ),
                TextField(
                  controller: _c.address,
                  minLines: 1,
                  maxLines: 3,
                  keyboardType: TextInputType.streetAddress,
                  textCapitalization: TextCapitalization.words,
                  inputFormatters: [LengthLimitingTextInputFormatter(500)],
                  style: inter(16, c.ink),
                  decoration: const InputDecoration(labelText: 'Address', hintText: 'House, street, area'),
                ),
                TextField(
                  controller: _c.city,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [LengthLimitingTextInputFormatter(60)],
                  style: inter(16, c.ink),
                  decoration: const InputDecoration(labelText: 'City'),
                ),
              ],
            ],
          ),
        ),
        if (matches.isNotEmpty) ...[
          const SizedBox(height: 8),
          _Suggestions(matches: matches, exact: exact, onUse: _use),
        ],
        ...footerCard,
      ],
    );
  }

  /// Saved customers matching what's typed: by phone prefix, or by name.
  List<Customer> _matches(AsyncValue<List<Customer>> value) {
    final list = _sticky.keep(value).value ?? const <Customer>[];
    final digits = _c.mobileDigits;
    final shown = _byPhone ? list.where((c) => c.mobile.startsWith(digits)) : list;
    return shown.take(3).toList();
  }
}

/// "Already saved" matches under the field being typed, each with a Use button.
class _Suggestions extends StatelessWidget {
  const _Suggestions({required this.matches, required this.exact, required this.onUse});
  final List<Customer> matches;
  final bool exact;
  final ValueChanged<Customer> onUse;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Container(
      decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(16)),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            exact ? 'This number is already saved' : 'Saved customers',
            style: inter(13, c.accentText, weight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          for (final m in matches)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  InitialsAvatar(name: m.name, size: 32),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          m.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: inter(15, c.ink, weight: FontWeight.w500),
                        ),
                        if (m.mobile.isNotEmpty || m.city.isNotEmpty)
                          Text(
                            [if (m.mobile.isNotEmpty) m.mobile, if (m.city.isNotEmpty) m.city].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: inter(13, c.secondary).copyWith(fontFeatures: clarityTabular),
                          ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => onUse(m),
                    style: TextButton.styleFrom(
                      backgroundColor: c.surface,
                      foregroundColor: c.accentText,
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: const StadiumBorder(),
                      textStyle: inter(14, c.accentText, weight: FontWeight.w600),
                    ),
                    child: const Text('Use'),
                  ),
                ],
              ),
            ),
          if (exact)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 4, right: 6),
              child: Text(
                'Someone else on this number? Just carry on and save.',
                style: inter(13, c.secondary, height: 1.35),
              ),
            ),
        ],
      ),
    );
  }
}

/// "RX-0007 · 28 Nov 2026" for a form's header, before the record is saved.
String formHeader(String? number, DateTime date) => '${number ?? 'Number given on save'}  ·  ${formatDate(date)}';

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
    builder: (ctx) => ClarityAlert(
      title: 'Number already saved',
      message:
          '${entry.mobileDigits} is saved as ${same.name}${same.city.isEmpty ? '' : ', ${same.city}'}. '
          'Is this the same person?',
      action: 'Yes, use ${same.name.split(' ').first}',
      cancel: 'No, new customer',
    ),
  );
  if (choice == null) return false;
  if (choice) entry.link(same);
  return true;
}
