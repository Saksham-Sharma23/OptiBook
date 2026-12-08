import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/models/bill.dart';
import '../../widgets/common.dart';

/// Bottom sheet asking for a payment amount and mode. [suggested] pre-fills the balance.
Future<Payment?> askPayment(
  BuildContext context, {
  double? suggested,
  String title = 'Receive payment',
  String action = 'Add payment',
}) {
  final amount = TextEditingController(
      text: suggested == null || suggested <= 0 ? '' : suggested.toStringAsFixed(suggested % 1 == 0 ? 0 : 2));
  var mode = PaymentMode.cash;
  return showModalBottomSheet<Payment>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        void submit() {
          final v = double.tryParse(amount.text.trim());
          if (v == null || v <= 0) return;
          Motion.confirm();
          Navigator.pop(ctx, Payment(amount: v, mode: mode, date: DateTime.now()));
        }

        return Padding(
          padding: EdgeInsets.fromLTRB(Space.page, 0, Space.page, MediaQuery.viewInsetsOf(ctx).bottom + Space.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: ctx.text.titleLarge),
              if (suggested != null && suggested > 0) ...[
                const SizedBox(height: 2),
                Text('Balance ${money(suggested)}', style: ctx.text.bodyMedium?.copyWith(fontFeatures: tabular)),
              ],
              const SizedBox(height: Space.lg),
              TextField(
                controller: amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'))],
                style: ctx.text.headlineSmall?.copyWith(fontFeatures: tabular),
                decoration: const InputDecoration(labelText: 'Amount', prefixText: '₹  '),
                onSubmitted: (_) => submit(),
              ),
              const SizedBox(height: Space.lg),
              const FieldLabel('Paid by'),
              Segmented<PaymentMode>(
                values: PaymentMode.values,
                selected: mode,
                label: (m) => m.label,
                onChanged: (m) => setState(() => mode = m),
              ),
              const SizedBox(height: Space.xl),
              FilledButton(onPressed: submit, child: Text(action)),
            ],
          ),
        );
      },
    ),
  );
}
