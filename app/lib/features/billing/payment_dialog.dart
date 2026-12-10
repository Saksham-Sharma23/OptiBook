import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/format.dart';
import '../../core/motion.dart';
import '../../data/models/bill.dart';
import '../../widgets/clarity_page.dart';

/// Bottom sheet asking for a payment amount and mode. [suggested] pre-fills the balance.
Future<Payment?> askPayment(
  BuildContext context, {
  double? suggested,
  String title = 'Receive payment',
  String action = 'Add payment',
}) {
  final amount = TextEditingController(text: plainAmount(suggested));
  var mode = PaymentMode.cash;
  return showClaritySheet<Payment>(
    context,
    (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        void submit() {
          final v = double.tryParse(amount.text.trim());
          if (v == null || v <= 0) return;
          Motion.confirm();
          Navigator.pop(ctx, Payment(amount: v, mode: mode, date: DateTime.now()));
        }

        return Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(ctx).bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetTitle(title, subtitle: suggested != null && suggested > 0 ? 'Balance ${money(suggested)}' : null),
              const SizedBox(height: 18),
              AmountField(controller: amount, label: 'Amount', autofocus: true, onSubmitted: (_) => submit()),
              if (suggested != null && suggested > 0) ...[
                const SizedBox(height: 10),
                FullAmountChip(amount: suggested, onTap: () => setState(() => amount.text = plainAmount(suggested))),
              ],
              const SizedBox(height: 18),
              const FieldCaption('Paid by'),
              ClaritySegmented<PaymentMode>(
                values: PaymentMode.values,
                selected: mode,
                label: (m) => m.label,
                onChanged: (m) => setState(() => mode = m),
              ),
              const SizedBox(height: 22),
              ClarityButton(label: action, onPressed: submit),
            ],
          ),
        );
      },
    ),
  );
}

/// 1500 → "1500", 1500.5 → "1500.50"; nothing for no amount.
String plainAmount(double? v) => v == null || v <= 0 ? '' : v.toStringAsFixed(v % 1 == 0 ? 0 : 2);

/// The large ₹ amount box of the payment and delivery sheets.
class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    required this.controller,
    required this.label,
    this.autofocus = false,
    this.errorText,
    this.onChanged,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final String label;
  final bool autofocus;
  final String? errorText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
      cursorColor: c.accent,
      style: inter(30, c.ink, weight: FontWeight.w600, spacing: -0.8).copyWith(fontFeatures: clarityTabular),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: clarityField(context, label: label).copyWith(
        prefixText: '₹  ',
        prefixStyle: inter(30, c.secondary, weight: FontWeight.w500),
        errorText: errorText,
      ),
    );
  }
}

/// "Full ₹3,500": fills in the whole balance with one tap.
class FullAmountChip extends StatelessWidget {
  const FullAmountChip({super.key, required this.amount, required this.onTap});
  final double amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: c.accentSoft,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            Motion.tick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(
              'Full ${money(amount)}',
              style: inter(14, c.accentText, weight: FontWeight.w600).copyWith(fontFeatures: clarityTabular),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small heading above a control in a sheet, e.g. "Paid by".
class FieldCaption extends StatelessWidget {
  const FieldCaption(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2, bottom: 8),
    child: Text(text, style: inter(14, Clarity.of(context).secondary, weight: FontWeight.w600)),
  );
}
