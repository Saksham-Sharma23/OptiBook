import 'dart:convert';
import 'dart:typed_data';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/google.dart';

/// Somewhere prescription photos live outside the phone.
abstract class PhotoCloud {
  /// True when we can upload without asking the user (permission already given).
  Future<bool> isConnected();

  /// Asks the user for permission (must be called from a button tap). Returns success.
  Future<bool> connect();

  /// Uploads a JPEG into the customer's own folder and returns its id.
  /// [customerId] identifies the folder (so renaming a customer reuses it);
  /// [customerFolderName] is what the owner sees in Drive.
  Future<String> upload(
    Uint8List bytes,
    String fileName, {
    required String customerId,
    required String customerFolderName,
  });

  /// Downloads a photo by id.
  Future<Uint8List> download(String fileId);

  /// Saves any file (e.g. a data export) into OptiBook/[folder] and returns its id.
  Future<String> uploadFile(Uint8List bytes, String fileName, {required String mimeType, String folder = kDriveExportFolder});
}

/// Thrown when Drive access isn't granted (yet).
class DriveNotConnected implements Exception {
  const DriveNotConnected();
}

/// Only files this app creates are visible to it; the owner's other Drive files stay private.
const driveFileScope = 'https://www.googleapis.com/auth/drive.file';

/// Folder layout in the owner's Drive:
/// OptiBook / Prescriptions / {Customer (mobile)} / {RX-0042 · 27 Nov 2026 · 1.jpg}
const kDriveRootFolder = 'OptiBook';
const kDrivePhotoFolder = 'Prescriptions';
const kDriveExportFolder = 'Exports';
const _folderMime = 'application/vnd.google-apps.folder';
/// Phone preferences holding this account's Drive folder ids (cleared on sign-out).
const kDriveFolderPref = 'driveFolderId';
const kDriveCustomerFoldersPref = 'driveCustomerFolders';

/// Builds a Drive `multipart/related` upload body (JSON metadata + file bytes).
Uint8List buildMultipartRelated({
  required Map<String, Object?> metadata,
  required Uint8List bytes,
  required String boundary,
  String contentType = 'image/jpeg',
}) {
  final b = BytesBuilder()
    ..add(utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n'))
    ..add(utf8.encode(jsonEncode(metadata)))
    ..add(utf8.encode('\r\n--$boundary\r\nContent-Type: $contentType\r\n\r\n'))
    ..add(bytes)
    ..add(utf8.encode('\r\n--$boundary--'));
  return b.toBytes();
}

String _clean(String s) => s.replaceAll(RegExp(r'[^\w\s().-]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Photo file name inside the customer's folder, e.g. "RX-0042 · 27 Nov 2026 · 1.jpg".
String drivePhotoName(String rxNo, DateTime date, int index) =>
    '${_clean(rxNo)} · ${date.day} ${_months[date.month - 1]} ${date.year} · $index.jpg';

/// Customer folder name, e.g. "Ramesh Kumar (9876543210)". The mobile number
/// tells apart customers who share a name.
String driveCustomerFolderName(String name, String mobile) {
  final n = _clean(name).isEmpty ? 'Customer' : _clean(name);
  return mobile.trim().isEmpty ? n : '$n (${mobile.trim()})';
}

/// Drive query strings quote values with single quotes; escape them.
String driveQueryValue(String v) => v.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

class GoogleDrivePhotoCloud implements PhotoCloud {
  GoogleDrivePhotoCloud({this.prefs, http.Client? client}) : _http = client ?? http.Client();

  /// Remembers the Drive folder id on this phone.
  final SharedPreferences? prefs;
  final http.Client _http;
  String? _folderId;

  static const _api = 'https://www.googleapis.com/drive/v3/files';
  static const _uploadApi = 'https://www.googleapis.com/upload/drive/v3/files';

  Future<String?> _silentToken() async {
    await ensureGoogleSignIn();
    final auth = await GoogleSignIn.instance.authorizationClient.authorizationForScopes(const [driveFileScope]);
    return auth?.accessToken;
  }

  Future<String> _token() async => await _silentToken() ?? (throw const DriveNotConnected());

  @override
  Future<bool> isConnected() async {
    try {
      return await _silentToken() != null;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> connect() async {
    try {
      await ensureGoogleSignIn();
      await GoogleSignIn.instance.authorizationClient.authorizeScopes(const [driveFileScope]);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Sends an authorised request; on 401 refreshes the token once.
  Future<http.Response> _send(Future<http.Response> Function(Map<String, String> headers) request) async {
    var token = await _token();
    var res = await request({'Authorization': 'Bearer $token'});
    if (res.statusCode == 401) {
      await GoogleSignIn.instance.authorizationClient.clearAuthorizationToken(accessToken: token);
      token = await _token();
      res = await request({'Authorization': 'Bearer $token'});
    }
    if (res.statusCode >= 400) {
      throw http.ClientException('Drive error ${res.statusCode}: ${res.body}');
    }
    return res;
  }

  Future<Map<String, dynamic>?> _findFolderWhere(String condition, String parent) async {
    final q = "mimeType = '$_folderMime' and trashed = false and '$parent' in parents and $condition";
    final res = await _send((h) => _http.get(
          Uri.parse(_api).replace(queryParameters: {'q': q, 'fields': 'files(id,name)', 'spaces': 'drive'}),
          headers: h,
        ));
    final files = (jsonDecode(res.body)['files'] as List?) ?? const [];
    return files.isEmpty ? null : (files.first as Map).cast<String, dynamic>();
  }

  Future<String?> _findFolder(String name, String parent) async =>
      (await _findFolderWhere("name = '${driveQueryValue(name)}'", parent))?['id'] as String?;

  Future<String> _createFolder(String name, String parent, {Map<String, String>? appProperties}) async {
    final res = await _send((h) => _http.post(
          Uri.parse('$_api?fields=id'),
          headers: {...h, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'name': name,
            'mimeType': _folderMime,
            'parents': [parent],
            'appProperties': ?appProperties,
          }),
        ));
    return jsonDecode(res.body)['id'] as String;
  }

  Map<String, String> _customerFolderCache() {
    final raw = prefs?.getString(kDriveCustomerFoldersPref);
    return raw == null ? {} : (jsonDecode(raw) as Map).cast<String, String>();
  }

  /// The customer's folder inside Prescriptions. Found by a hidden customerId tag,
  /// so a renamed customer keeps one folder (renamed to match). Created if missing.
  Future<String> _customerFolder(String customerId, String folderName) async {
    final cache = _customerFolderCache();
    final cachedId = cache[customerId];
    if (cachedId != null) return cachedId;

    final parent = await _photoFolder();
    final tag = "appProperties has { key='customerId' and value='${driveQueryValue(customerId)}' }";
    final found = await _findFolderWhere(tag, parent);
    final String id;
    if (found != null) {
      id = found['id'] as String;
      if (found['name'] != folderName) {
        await _send((h) => _http.patch(
              Uri.parse('$_api/$id'),
              headers: {...h, 'Content-Type': 'application/json'},
              body: jsonEncode({'name': folderName}),
            ));
      }
    } else {
      id = await _createFolder(folderName, parent, appProperties: {'customerId': customerId});
    }
    cache[customerId] = id;
    await prefs?.setString(kDriveCustomerFoldersPref, jsonEncode(cache));
    return id;
  }

  /// The OptiBook folder at the top of the owner's Drive, created on first use.
  Future<String> _rootFolder() async =>
      await _findFolder(kDriveRootFolder, 'root') ?? await _createFolder(kDriveRootFolder, 'root');

  /// OptiBook/Prescriptions, created on first use and remembered on this phone.
  Future<String> _photoFolder() async {
    final cached = _folderId ?? prefs?.getString(kDriveFolderPref);
    if (cached != null) return _folderId = cached;
    final root = await _rootFolder();
    final photos = await _findFolder(kDrivePhotoFolder, root) ?? await _createFolder(kDrivePhotoFolder, root);
    await prefs?.setString(kDriveFolderPref, photos);
    return _folderId = photos;
  }

  @override
  Future<String> upload(
    Uint8List bytes,
    String fileName, {
    required String customerId,
    required String customerFolderName,
  }) async {
    Future<String> attempt() async =>
        _post(bytes, fileName, 'image/jpeg', await _customerFolder(customerId, customerFolderName));

    try {
      return await attempt();
    } on http.ClientException catch (e) {
      // A remembered folder may have been deleted from Drive: find/create them again once.
      if (!e.message.contains('404')) rethrow;
      _folderId = null;
      await prefs?.remove(kDriveFolderPref);
      await prefs?.remove(kDriveCustomerFoldersPref);
      return attempt();
    }
  }

  /// Uploads [bytes] as a new file in folder [parent] and returns its id.
  Future<String> _post(Uint8List bytes, String fileName, String mimeType, String parent) async {
    final boundary = 'optibook${DateTime.now().microsecondsSinceEpoch}';
    final body = buildMultipartRelated(
      metadata: {'name': fileName, 'parents': [parent], 'mimeType': mimeType},
      bytes: bytes,
      boundary: boundary,
      contentType: mimeType,
    );
    final res = await _send((h) => _http.post(
          Uri.parse('$_uploadApi?uploadType=multipart&fields=id'),
          headers: {...h, 'Content-Type': 'multipart/related; boundary=$boundary'},
          body: body,
        ));
    return jsonDecode(res.body)['id'] as String;
  }

  @override
  Future<String> uploadFile(Uint8List bytes, String fileName,
      {required String mimeType, String folder = kDriveExportFolder}) async {
    final root = await _rootFolder();
    final parent = await _findFolder(folder, root) ?? await _createFolder(folder, root);
    return _post(bytes, fileName, mimeType, parent);
  }

  @override
  Future<Uint8List> download(String fileId) async {
    final res = await _send((h) => _http.get(Uri.parse('$_api/$fileId?alt=media'), headers: h));
    return res.bodyBytes;
  }
}
