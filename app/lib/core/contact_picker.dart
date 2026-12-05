import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart';

/// A phone number chosen from the phone's contacts.
class PickedContact {
  const PickedContact({required this.name, required this.mobile});
  final String name;

  /// Digits only, Indian numbers reduced to 10 digits (see [normaliseMobile]).
  final String mobile;
}

const _channel = MethodChannel('optibook/contacts');

/// True where the contact chooser exists (Android).
bool get canPickContacts => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Opens Android's contact chooser. Null if the person closed it without choosing.
/// Only the chosen entry is shared with the app (no contacts permission needed).
/// Throws a [PlatformException] if the phone has no contacts app.
Future<PickedContact?> pickPhoneContact() async {
  final m = await _channel.invokeMapMethod<String, String?>('pickPhone');
  if (m == null) return null;
  return PickedContact(name: (m['name'] ?? '').trim(), mobile: normaliseMobile(m['number'] ?? ''));
}

/// "+91 98765-43210", "098765 43210", "919876543210" → "9876543210".
/// Other numbers keep their digits (at most 15, the longest phone numbers).
String normaliseMobile(String raw) {
  var d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.length == 12 && d.startsWith('91')) d = d.substring(2);
  if (d.length == 11 && d.startsWith('0')) d = d.substring(1);
  return d.length > 15 ? d.substring(d.length - 15) : d;
}
