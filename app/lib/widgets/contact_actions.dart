import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'common.dart';

String _intl(String mobile) {
  final digits = mobile.replaceAll(RegExp(r'\D'), '');
  return digits.length == 10 ? '91$digits' : digits;
}

Future<void> callNumber(BuildContext context, String mobile) async {
  final ok = await launchUrl(Uri(scheme: 'tel', path: mobile));
  if (!ok && context.mounted) toast(context, 'Could not open the dialer');
}

/// Opens WhatsApp chat with [mobile], optionally with a pre-filled message.
Future<void> openWhatsApp(BuildContext context, String mobile, [String message = '']) async {
  final uri = Uri.parse('https://wa.me/${_intl(mobile)}${message.isEmpty ? '' : '?text=${Uri.encodeComponent(message)}'}');
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) toast(context, 'Could not open WhatsApp');
}
