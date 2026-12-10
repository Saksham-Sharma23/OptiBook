import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'birthdays.dart' show kBirthdaysWishedPref;
import 'photos/photo_cloud.dart' show kDriveCustomerFoldersPref, kDriveFolderPref;
import 'photos/photo_sync.dart' show kFailedUploadsPref, kPendingUploadsPref, kUploadedPhotosPref;
import 'prefs.dart';
import 'session.dart';
import 'sync_status.dart';
import '../core/telemetry.dart';

/// Preferences that belong to the signed-in shop. Device settings (app lock,
/// hide in recent apps) are kept on sign-out.
const kShopScopedPrefs = [
  kPendingUploadsPref,
  kFailedUploadsPref,
  kUploadedPhotosPref,
  kDriveFolderPref,
  kDriveCustomerFoldersPref,
  kCachedShopPref,
  kBirthdaysWishedPref,
];

/// Folders under the app's storage that hold shop photos.
const _photoFolders = ['rx_photos', 'drive_photos'];

final deviceDataProvider = Provider<DeviceData>(
  (ref) => DeviceData(ref.watch(firestoreProvider), ref.watch(prefsProvider)),
);

/// The signed-in shop's data stored on this phone: Firestore's offline copy,
/// prescription photos and shop preferences.
class DeviceData {
  DeviceData(this._db, this._prefs);
  final FirebaseFirestore _db;
  final SharedPreferences? _prefs;

  /// True once every change made on this phone has reached the cloud. False if
  /// some are still waiting after [timeout] (usually: no internet).
  Future<bool> allSynced({Duration timeout = const Duration(seconds: 4)}) async {
    try {
      await _db.waitForPendingWrites().timeout(timeout);
      return true;
    } on TimeoutException {
      return false;
    } catch (_) {
      return true; // Not signed in to Firestore, or nothing to wait for.
    }
  }

  /// Removes the shop's data from this phone. Called after sign-out, so the next
  /// person to use the phone (or whoever finds it) can't read customer records.
  /// Unsynced changes are lost: check [allSynced] first and warn the user.
  Future<void> wipe() async {
    try {
      // terminate() stops all listeners; clearPersistence() then deletes the offline
      // copy. The next Firestore call starts a fresh, empty instance.
      await _db.terminate();
      await _db.clearPersistence();
    } catch (e) {
      Telemetry.error(e, null, reason: 'Could not clear the Firestore cache');
    }
    WriteTracker.instance.reset(); // their unsent writes were just deleted with the cache
    for (final key in kShopScopedPrefs) {
      await _prefs?.remove(key);
    }
    if (kIsWeb) return;
    try {
      final roots = [await getApplicationDocumentsDirectory(), await getApplicationSupportDirectory()];
      for (final root in roots) {
        for (final name in _photoFolders) {
          final dir = Directory('${root.path}/$name');
          if (await dir.exists()) await dir.delete(recursive: true);
        }
      }
    } catch (e) {
      Telemetry.error(e, null, reason: 'Could not delete photo folders');
    }
  }
}
