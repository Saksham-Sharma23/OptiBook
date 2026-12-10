// The WhatsApp messages the shop sends its customers, in a few styles the owner picks
// from in Settings → Customer messages. Edit the wording here. They greet the customer
// by first name and never mention bill or order numbers, which mean nothing to them.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../data/models/bill.dart';
import '../../data/models/shop.dart';
import '../../data/prefs.dart';

/// How a message sounds. Every message has one wording per style.
enum MessageStyle {
  friendly('Friendly'),
  short('Short'),
  formal('Formal'),
  hindi('Hindi'),

  /// The owner's own words (see [fillTemplate]).
  custom('Write your own');

  const MessageStyle(this.label);
  final String label;
}

/// "Your order is ready", with the balance to bring if any is left.
/// Sent from the order's page and from its card on the Orders tab.
String readyMessage(Bill bill, ShopSettings shop, [MessageStyle style = MessageStyle.friendly, String custom = '']) {
  if (style == MessageStyle.custom) {
    if (custom.trim().isEmpty) return readyMessage(bill, shop);
    return fillTemplate(custom, bill, shop);
  }
  final name = greetingName(bill.customerName);
  final at = _shopName(shop, style);
  final due = bill.hasDue ? money(bill.balance) : null;
  return switch (style) {
    MessageStyle.friendly =>
      'Hi $name, good news! Your order is ready at $at. You can pick it up whenever it suits you.'
          '${due == null ? '' : ' The balance is $due.'} See you soon!',
    MessageStyle.short => 'Hi $name, your order is ready at $at.${due == null ? '' : ' Balance: $due.'} See you soon!',
    MessageStyle.formal =>
      'Dear $name, we are pleased to let you know that your order is ready for collection at $at.'
          '${due == null ? '' : ' The balance payable is $due.'} Thank you for choosing us.',
    MessageStyle.hindi =>
      'नमस्ते $name जी, आपका ऑर्डर $at पर तैयार है। आप अपनी सुविधा से आकर ले जाइए।'
          '${due == null ? '' : ' बाकी राशि: $due।'} धन्यवाद!',
    MessageStyle.custom => throw StateError('handled above'),
  };
}

/// A gentle nudge about money still owed on a delivered order.
String paymentReminder(Bill bill, ShopSettings shop, [MessageStyle style = MessageStyle.friendly, String custom = '']) {
  if (style == MessageStyle.custom) {
    if (custom.trim().isEmpty) return paymentReminder(bill, shop);
    return fillTemplate(custom, bill, shop);
  }
  final name = greetingName(bill.customerName);
  final from = _shopName(shop, style);
  final due = money(bill.balance);
  return switch (style) {
    MessageStyle.friendly =>
      'Hi $name, hope you’re doing well! Just a friendly reminder from $from: $due is still pending from '
          'your last visit. Please pay whenever it’s convenient. Thank you!',
    MessageStyle.short => 'Hi $name, a reminder from $from: $due is pending. Thank you!',
    MessageStyle.formal =>
      'Dear $name, this is a reminder from $from that $due is outstanding on your account. '
          'Kindly clear it at your convenience. Thank you.',
    MessageStyle.hindi =>
      'नमस्ते $name जी, $from की ओर से याद दिला रहे हैं कि आपके $due बाकी हैं। '
          'अपनी सुविधा से भुगतान कर दीजिए। धन्यवाद!',
    MessageStyle.custom => throw StateError('handled above'),
  };
}

// ------------------------------------------------------------------ the owner's own words

/// What a "Write your own" message starts as, for the owner to change.
const kReadyTemplate = 'Hi {name}, your order is ready at {shop}.[ The balance is {balance}.] See you soon!';
const kReminderTemplate = 'Hi {name}, a reminder from {shop}: {balance} is still pending. Thank you!';

/// The longest message the owner can write.
const kMaxTemplateLength = 600;

/// The owner's own message for [bill]: {name} becomes the customer's first name, {shop} the
/// shop's name and {balance} what is still to pay. A part in [square brackets] is kept only
/// when something is due, so "[Please bring {balance}.]" vanishes once it's all paid.
String fillTemplate(String template, Bill bill, ShopSettings shop) {
  final due = bill.hasDue ? money(bill.balance) : null;
  var text = template.replaceAllMapped(RegExp(r'\[([^\[\]]*)\]'), (m) => due == null ? '' : m[1]!);
  text = text.replaceAllMapped(RegExp(r'\{\s*(name|shop|balance)\s*\}', caseSensitive: false), (m) {
    return switch (m[1]!.toLowerCase()) {
      'name' => greetingName(bill.customerName),
      'shop' => _shopName(shop, MessageStyle.friendly),
      _ => due ?? money(0),
    };
  });
  // Tidy what a removed part leaves behind: doubled spaces, a space before a full stop.
  return text
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
      .replaceAllMapped(RegExp(r' +([.,!?।])'), (m) => m[1]!)
      .split('\n')
      .map((l) => l.trim())
      .join('\n')
      .trim();
}

const _titles = {'mr', 'mrs', 'ms', 'miss', 'dr', 'shri', 'sri', 'smt', 'kumari'};

/// How to address the customer: their first name ("Ramesh Kumar" → "Ramesh"). Kept whole
/// when it starts with a title ("Mr Sharma", "Dr. Mehta"), and "there" when there's no name.
String greetingName(String fullName) {
  final words = fullName.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return 'there';
  if (_titles.contains(words.first.toLowerCase().replaceAll('.', ''))) return words.join(' ');
  return words.first;
}

String _shopName(ShopSettings shop, MessageStyle style) =>
    shop.name.trim().isNotEmpty ? shop.name.trim() : (style == MessageStyle.hindi ? 'हमारी दुकान' : 'our shop');

// ------------------------------------------------------------------ the owner's choice

/// The style chosen for each message, kept on this phone.
final readyStyleProvider = NotifierProvider<MessageStyleChoice, MessageStyle>(
  () => MessageStyleChoice('readyMessageStyle'),
);
final reminderStyleProvider = NotifierProvider<MessageStyleChoice, MessageStyle>(
  () => MessageStyleChoice('reminderMessageStyle'),
);

/// The owner's own wording for each message, kept on this phone. Empty until written.
final readyCustomProvider = NotifierProvider<CustomMessageText, String>(() => CustomMessageText('readyMessageCustom'));
final reminderCustomProvider = NotifierProvider<CustomMessageText, String>(
  () => CustomMessageText('reminderMessageCustom'),
);

class CustomMessageText extends Notifier<String> {
  CustomMessageText(this._key);
  final String _key;

  @override
  String build() => ref.watch(prefsProvider)?.getString(_key) ?? '';

  Future<void> set(String text) async {
    final t = text.trim();
    state = t.length > kMaxTemplateLength ? t.substring(0, kMaxTemplateLength) : t;
    await ref.read(prefsProvider)?.setString(_key, state);
  }
}

class MessageStyleChoice extends Notifier<MessageStyle> {
  MessageStyleChoice(this._key);
  final String _key;

  @override
  MessageStyle build() {
    final saved = ref.watch(prefsProvider)?.getString(_key);
    return MessageStyle.values.firstWhere((s) => s.name == saved, orElse: () => MessageStyle.friendly);
  }

  Future<void> set(MessageStyle style) async {
    state = style;
    await ref.read(prefsProvider)?.setString(_key, style.name);
  }
}
