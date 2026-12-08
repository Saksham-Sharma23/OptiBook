import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

// Saving files to the phone's Downloads folder (see MainActivity.kt, "optibook/files").

const _channel = MethodChannel('optibook/files');

/// A file saved to Downloads: where it is, to open it, and the name it got
/// (Android adds " (1)" when the name is taken).
typedef SavedFile = ({String uri, String name});

/// Whether this phone can save straight to Downloads (Android 10 and newer;
/// [saveToDownloads] says no on older ones).
bool get canSaveToDownloads => !kIsWeb && Platform.isAndroid;

/// Saves [bytes] as Downloads/OptiBook/[name]. Null when this phone can't
/// (Android 9 and older): offer the share sheet instead. Throws
/// [MissingPluginException] in an app hot-restarted from a build made before
/// this existed, and [PlatformException] if the phone refuses the write.
Future<SavedFile?> saveToDownloads(String name, Uint8List bytes, {String mime = 'application/pdf'}) async {
  final r = await _channel.invokeMapMethod<String, String>('saveToDownloads', {
    'name': name,
    'bytes': bytes,
    'mime': mime,
  });
  return r == null ? null : (uri: r['uri']!, name: r['name'] ?? name);
}

/// Opens a file saved by [saveToDownloads] in the phone's PDF viewer. False if
/// no app on the phone can open it.
Future<bool> openSaved(SavedFile file, {String mime = 'application/pdf'}) async =>
    await _channel.invokeMethod<bool>('open', {'uri': file.uri, 'mime': mime}) ?? false;

/// A file name from [parts], without characters Android or Windows refuse.
String safeFileName(List<String> parts, String extension) {
  final name = parts
      .where((p) => p.trim().isNotEmpty)
      .join(' - ')
      .replaceAll(RegExp(r'[\/:*?"<>|\x00-\x1F]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return '${name.isEmpty ? 'OptiBook' : name}.$extension';
}
