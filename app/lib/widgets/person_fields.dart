import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clarity.dart';
import '../core/theme.dart';
import '../data/models/customer.dart';

// Fields for a customer's personal details, shared by the customer form and
// the customer part of the new-bill and new-prescription forms.

/// A date of birth typed as DD/MM/YYYY, or null while it's incomplete or not a
/// real, past date.
DateTime? parseDob(String text) {
  final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text.trim());
  if (m == null) return null;
  final (d, mo, y) = (int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  final date = DateTime(y, mo, d);
  // DateTime rolls 31/02 over into March; a real date comes back unchanged.
  if (date.day != d || date.month != mo || date.year != y) return null;
  if (y < 1900 || date.isAfter(DateUtils.dateOnly(DateTime.now()))) return null;
  return date;
}

/// What's wrong with a typed date of birth, or null if it's fine or empty.
String? dobProblem(String text) {
  final s = text.trim();
  if (s.isEmpty || parseDob(s) != null) return null;
  return RegExp(r'^\d{1,2}/\d{1,2}/\d{4}$').hasMatch(s) ? 'Check the date of birth' : 'Type it as DD/MM/YYYY';
}

/// "14/03/1992", as the date of birth field shows it.
String dobText(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year.toString().padLeft(4, '0')}';

/// Adds the slashes while a date is typed: 14031992 becomes 14/03/1992. A slash
/// appears only once a digit follows it, so backspace never gets stuck on one.
class _DateMask extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue next) {
    final d = next.text.replaceAll(RegExp(r'\D'), '');
    final digits = d.length > 8 ? d.substring(0, 8) : d;
    final b = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == 2 || i == 4) b.write('/');
      b.write(digits[i]);
    }
    final text = b.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Date of birth and age side by side. Once the date of birth is a real date,
/// the age is worked out from it and can't be typed over; without one, the age
/// is typed as before.
class DobAgeFields extends StatefulWidget {
  const DobAgeFields({super.key, required this.dob, required this.age, this.icons = false});
  final TextEditingController dob;
  final TextEditingController age;

  /// The short "DOB" label, for narrow forms (the order and prescription forms).
  final bool icons;

  @override
  State<DobAgeFields> createState() => _DobAgeFieldsState();
}

class _DobAgeFieldsState extends State<DobAgeFields> {
  DateTime? _dob;

  @override
  void initState() {
    super.initState();
    widget.dob.addListener(_sync);
    _dob = parseDob(widget.dob.text);
  }

  @override
  void didUpdateWidget(covariant DobAgeFields old) {
    super.didUpdateWidget(old);
    if (old.dob != widget.dob) {
      old.dob.removeListener(_sync);
      widget.dob.addListener(_sync);
      _sync();
    }
  }

  @override
  void dispose() {
    widget.dob.removeListener(_sync);
    super.dispose();
  }

  void _sync() {
    final dob = parseDob(widget.dob.text);
    if (dob != null) {
      final age = '${ageOn(dob, DateTime.now())}';
      if (widget.age.text != age) widget.age.text = age;
    }
    if (dob != _dob && mounted) setState(() => _dob = dob);
  }

  Future<void> _pick() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      helpText: 'Date of birth',
      // Years first: scrolling months back to a birth year is slow.
      initialDatePickerMode: DatePickerMode.year,
      firstDate: DateTime(1900),
      lastDate: now,
      initialDate: _dob ?? DateTime(now.year - 30, now.month, now.day),
    );
    if (picked != null) widget.dob.text = dobText(picked);
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    final fromDob = _dob != null;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextFormField(
            controller: widget.dob,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            inputFormatters: [_DateMask()],
            autovalidateMode: AutovalidateMode.onUnfocus,
            validator: (v) => dobProblem(v ?? ''),
            style: const TextStyle(fontFamily: 'Inter', fontSize: 17, fontFeatures: tabular),
            decoration: InputDecoration(
              // The compact form (with icons) is too narrow for the full words.
              labelText: widget.icons ? 'DOB' : 'Date of birth',
              hintText: 'DD/MM/YYYY',
              suffixIcon: IconButton(
                tooltip: 'Pick the date',
                onPressed: _pick,
                icon: Icon(Icons.calendar_month_outlined, color: Clarity.of(context).accentText),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 104,
          child: TextFormField(
            controller: widget.age,
            readOnly: fromDob,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            inputFormatters: [...digits, LengthLimitingTextInputFormatter(3)],
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 17,
              fontFeatures: tabular,
              color: fromDob ? Clarity.of(context).secondary : null,
            ),
            validator: (v) => (int.tryParse(v ?? '') ?? 0) > 120 ? 'Check the age' : null,
            decoration: const InputDecoration(labelText: 'Age', suffixText: 'yrs'),
          ),
        ),
      ],
    );
  }
}

/// Male / Female / Other, under a "Sex" label. Tapping the chosen one again clears it.
class SexField extends StatelessWidget {
  const SexField({super.key, required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 8),
        child: Text('Sex', style: inter(14, Clarity.of(context).secondary, weight: FontWeight.w600)),
      ),
      ClaritySegmented<String>(
        values: kGenderLabels.keys.toList(),
        selected: value,
        label: (v) => kGenderLabels[v]!,
        onChanged: (v) => onChanged(value == v ? '' : v),
      ),
    ],
  );
}
