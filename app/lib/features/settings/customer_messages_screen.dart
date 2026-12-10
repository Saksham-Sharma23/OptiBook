import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../data/models/bill.dart';
import '../../data/models/customer.dart';
import '../../data/models/shop.dart';
import '../../data/providers.dart';
import '../../widgets/clarity_page.dart';
import '../billing/customer_messages.dart';

/// A sample order for the previews: Ramesh Kumar, ₹1,500 still to pay (or nothing).
Bill _sample({bool paid = false}) => Bill(
  id: 'sample',
  billNo: '',
  customerId: '',
  customerName: 'Ramesh Kumar',
  customerMobile: '',
  date: DateTime(2026),
  status: OrderStatus.ready,
  items: const [BillItem(name: 'Spectacles', rate: 2500)],
  payments: [Payment(id: 'p', amount: paid ? 2500 : 1000, date: DateTime(2026))],
);

/// The sample customer for the birthday wish preview.
final _sampleCustomer = Customer(id: 'sample', name: 'Ramesh Kumar', mobile: '', createdAt: DateTime(2026));

/// One of the messages, with what the screen needs to show and change it.
class _Message {
  const _Message({
    required this.heading,
    required this.editorTitle,
    required this.style,
    required this.custom,
    required this.starter,
    required this.render,
    this.hasBalance = true,
    this.hasOptionalBalance = false,
  });
  final String heading;
  final String editorTitle;
  final NotifierProvider<MessageStyleChoice, MessageStyle> style;
  final NotifierProvider<CustomMessageText, String> custom;

  /// What "Write your own" starts from the first time.
  final String starter;

  /// The message in [style] (with the owner's [custom] text) for the sample customer:
  /// with ₹1,500 still to pay, or fully [paid].
  final String Function(ShopSettings shop, MessageStyle style, String custom, {required bool paid}) render;

  /// Whether the message can mention the balance ({balance}); a birthday wish can't.
  final bool hasBalance;

  /// Whether the balance can be absent (an order ready and fully paid), so the
  /// [square brackets] part is worth explaining.
  final bool hasOptionalBalance;
}

final _messages = [
  _Message(
    heading: 'When an order is ready',
    editorTitle: 'Your “order ready” message',
    style: readyStyleProvider,
    custom: readyCustomProvider,
    starter: kReadyTemplate,
    render: (shop, s, c, {required paid}) => readyMessage(_sample(paid: paid), shop, s, c),
    hasOptionalBalance: true,
  ),
  _Message(
    heading: 'Payment reminder',
    editorTitle: 'Your payment reminder',
    style: reminderStyleProvider,
    custom: reminderCustomProvider,
    starter: kReminderTemplate,
    render: (shop, s, c, {required paid}) => paymentReminder(_sample(paid: paid), shop, s, c),
  ),
  _Message(
    heading: 'Birthday wish',
    editorTitle: 'Your birthday wish',
    style: birthdayStyleProvider,
    custom: birthdayCustomProvider,
    starter: kBirthdayTemplate,
    render: (shop, s, c, {required paid}) => birthdayWish(_sampleCustomer, shop, s, c),
    hasBalance: false,
  ),
];

/// Settings → Customer messages: how the WhatsApp messages to customers sound. Each
/// style is shown in full, as the customer would get it, with a sample customer.
/// "Write your own" opens an editor.
class CustomerMessagesScreen extends ConsumerWidget {
  const CustomerMessagesScreen({super.key});

  Future<void> _write(BuildContext context, WidgetRef ref, _Message m, ShopSettings shop) async {
    final current = ref.read(m.custom);
    final text = await showClaritySheet<String>(
      context,
      (_) => _TemplateEditor(message: m, shop: shop, initial: current.isEmpty ? m.starter : current),
    );
    if (text == null) return;
    await ref.read(m.custom.notifier).set(text);
    await ref.read(m.style.notifier).set(text.trim().isEmpty ? MessageStyle.friendly : MessageStyle.custom);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(settingsProvider).value ?? const ShopSettings(name: '');

    List<Widget> section(_Message m, {required double top}) {
      final selected = ref.watch(m.style);
      final custom = ref.watch(m.custom);
      return [
        ClaritySectionLabel(m.heading, top: top),
        ClarityGroup(
          children: [
            for (final s in MessageStyle.values)
              if (s == MessageStyle.custom)
                _StyleOption(
                  label: s.label,
                  preview: custom.isEmpty
                      ? 'Type the message in your own words. The customer’s name'
                            '${m.hasBalance ? ' and balance are' : ' is'} filled in for you.'
                      : m.render(shop, s, custom, paid: false),
                  selected: s == selected && custom.isNotEmpty,
                  action: custom.isEmpty ? 'Write' : 'Edit',
                  onTap: () => _write(context, ref, m, shop),
                )
              else
                _StyleOption(
                  label: s.label,
                  preview: m.render(shop, s, '', paid: false),
                  selected: s == selected,
                  onTap: () => ref.read(m.style.notifier).set(s),
                ),
          ],
        ),
      ];
    }

    return ClarityPage(
      title: 'Customer messages',
      children: [
        const SizedBox(height: 4),
        const ClarityFootnote(
          'Choose how WhatsApp messages to customers sound. WhatsApp opens with the message '
          'filled in, so you can still change it before sending.',
        ),
        ...section(_messages[0], top: 18),
        ...section(_messages[1], top: 22),
        ...section(_messages[2], top: 22),
        const SizedBox(height: 10),
        const ClarityFootnote('Shown here for a sample customer, Ramesh Kumar, with ₹1,500 still to pay.'),
        const SizedBox(height: 24),
      ],
    );
  }
}

/// One style: its name, the full message, and a tick when chosen. "Write your own"
/// also says what tapping does (Write or Edit).
class _StyleOption extends StatelessWidget {
  const _StyleOption({
    required this.label,
    required this.preview,
    required this.selected,
    required this.onTap,
    this.action,
  });
  final String label;
  final String preview;
  final bool selected;
  final VoidCallback onTap;
  final String? action;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Semantics(
      selected: selected,
      button: true,
      child: ClarityRow(
        title: label,
        titleWeight: selected ? FontWeight.w600 : FontWeight.w400,
        subtitle: preview,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (action != null) ...[
              Text(action!, style: inter(15, c.accentText, weight: FontWeight.w600)),
              const SizedBox(width: 8),
            ],
            SizedBox(width: 24, child: selected ? Icon(Icons.check_rounded, size: 22, color: c.accentText) : null),
          ],
        ),
        onTap: onTap,
      ),
    );
  }
}

/// Writing the owner's own message: the text, buttons that put in the name, shop and
/// balance, and a live preview. Pops the text on Save.
class _TemplateEditor extends StatefulWidget {
  const _TemplateEditor({required this.message, required this.shop, required this.initial});
  final _Message message;
  final ShopSettings shop;
  final String initial;

  @override
  State<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends State<_TemplateEditor> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  /// Puts [token] where the cursor is (or at the end).
  void _insert(String token) {
    final v = _text.value;
    final sel = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
    final text = v.text.replaceRange(sel.start, sel.end, token);
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: sel.start + token.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final m = widget.message;

    Widget preview(String label, {bool paid = false}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: inter(13, c.secondary, weight: FontWeight.w500)),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: c.field, borderRadius: BorderRadius.circular(12)),
          child: Text(
            _text.text.trim().isEmpty ? '…' : m.render(widget.shop, MessageStyle.custom, _text.text, paid: paid),
            style: inter(14.5, c.ink, height: 1.4),
          ),
        ),
      ],
    );

    Widget insertButton(String label, String token) => Padding(
      padding: const EdgeInsets.only(right: 8, bottom: 6),
      child: Material(
        color: c.field,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => _insert(token),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text('+ $label', style: inter(14, c.accentText, weight: FontWeight.w600)),
          ),
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 24),
      child: SingleChildScrollView(
        child: ListenableBuilder(
          listenable: _text,
          builder: (context, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SheetTitle(m.editorTitle, subtitle: 'WhatsApp opens with this filled in for each customer.'),
              const SizedBox(height: 14),
              TextField(
                controller: _text,
                minLines: 4,
                maxLines: 8,
                maxLength: kMaxTemplateLength,
                textCapitalization: TextCapitalization.sentences,
                decoration: clarityField(context, label: 'Message'),
              ),
              const SizedBox(height: 4),
              Wrap(
                children: [
                  insertButton('Name', '{name}'),
                  insertButton('Shop', '{shop}'),
                  if (m.hasBalance) insertButton('Balance', '{balance}'),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                m.hasBalance
                    ? '{name} becomes the customer’s first name, {shop} your shop’s name and {balance} what is '
                          'still to pay.${m.hasOptionalBalance ? ' Put a part in [square brackets] to leave it out '
                                    'when nothing is due.' : ''}'
                    : '{name} becomes the customer’s first name and {shop} your shop’s name.',
                style: inter(13, c.secondary, height: 1.4),
              ),
              const SizedBox(height: 16),
              preview(m.hasBalance ? 'Preview, ₹1,500 still to pay' : 'Preview'),
              if (m.hasOptionalBalance) ...[const SizedBox(height: 12), preview('Preview, fully paid', paid: true)],
              const SizedBox(height: 20),
              ClarityButton(label: 'Save and use this', onPressed: () => Navigator.pop(context, _text.text)),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => _text.value = TextEditingValue(
                  text: m.starter,
                  selection: TextSelection.collapsed(offset: m.starter.length),
                ),
                child: const Text('Start again'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
