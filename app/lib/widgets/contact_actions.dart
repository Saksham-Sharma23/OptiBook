import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'common.dart';

String _intl(String mobile) {
  final digits = mobile.replaceAll(RegExp(r'\D'), '');
  return digits.length == 10 ? '91$digits' : digits;
}

bool _missing(BuildContext context, String mobile) {
  if (mobile.trim().isNotEmpty) return false;
  toast(context, 'No mobile number saved for this customer. Add one from their profile.');
  return true;
}

Future<void> callNumber(BuildContext context, String mobile) async {
  if (_missing(context, mobile)) return;
  final ok = await launchUrl(Uri(scheme: 'tel', path: mobile));
  if (!ok && context.mounted) toast(context, 'Could not open the dialer');
}

/// Opens WhatsApp chat with [mobile], optionally with a pre-filled message.
/// True if WhatsApp opened (the person may still not send).
Future<bool> openWhatsApp(BuildContext context, String mobile, [String message = '']) async {
  if (_missing(context, mobile)) return false;
  final uri = Uri.parse(
    'https://wa.me/${_intl(mobile)}${message.isEmpty ? '' : '?text=${Uri.encodeComponent(message)}'}',
  );
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) toast(context, 'Could not open WhatsApp');
  return ok;
}

/// Opens WhatsApp with [message] filled in and lets the person choose the chat
/// (e.g. their lens supplier). True if WhatsApp opened.
Future<bool> shareOnWhatsApp(BuildContext context, String message) async {
  final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(message)}');
  var ok = false;
  try {
    ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } on Exception {
    ok = false;
  }
  if (!ok && context.mounted) toast(context, 'Could not open WhatsApp. Use Copy instead.');
  return ok;
}
