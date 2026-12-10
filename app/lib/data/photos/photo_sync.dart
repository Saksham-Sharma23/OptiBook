import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/telemetry.dart';
import '../models/prescription.dart';
import '../prefs.dart';
import '../providers.dart';
import 'photo_cloud.dart';

/// A photo taken on this phone that still has to reach Google Drive.
class PendingUpload {
  const PendingUpload({required this.rxId, required this.path, this.driveId, this.attempts = 0});
  final String rxId;
  final String path;

  /// Set once the file is in Drive. Only the prescription still has to point at it, so a
  /// failure after the upload never uploads the photo a second time.
  final String? driveId;

  /// Failed tries that were this photo's own problem (see [photoOwnProblem]).
  final int attempts;

  PendingUpload copyWith({String? driveId, int? attempts}) =>
      PendingUpload(rxId: rxId, path: path, driveId: driveId ?? this.driveId, attempts: attempts ?? this.attempts);

  Map<String, Object> toJson() => {
    'rxId': rxId,
    'path': path,
    'driveId': ?driveId,
    if (attempts > 0) 'attempts': attempts,
  };
  factory PendingUpload.fromJson(Map<String, dynamic> m) => PendingUpload(
    rxId: m['rxId'] as String,
    path: m['path'] as String,
    driveId: m['driveId'] as String?,
    attempts: (m['attempts'] as num?)?.toInt() ?? 0,
  );

  @override
  bool operator ==(Object other) => other is PendingUpload && other.rxId == rxId && other.path == path;
  @override
  int get hashCode => Object.hash(rxId, path);
}

class PhotoSyncState {
  const PhotoSyncState({this.pending = 0, this.failed = 0, this.connected, this.busy = false, this.lastError});
  final int pending;

  /// Photos set aside after [kMaxPhotoAttempts] failed tries; [PhotoSyncController.retryFailed]
  /// puts them back in the queue.
  final int failed;

  /// Null until checked.
  final bool? connected;
  final bool busy;
  final String? lastError;

  PhotoSyncState copyWith({int? pending, int? failed, bool? connected, bool? busy, String? Function()? lastError}) =>
      PhotoSyncState(
        pending: pending ?? this.pending,
        failed: failed ?? this.failed,
        connected: connected ?? this.connected,
        busy: busy ?? this.busy,
        lastError: lastError != null ? lastError() : this.lastError,
      );
}

final photoCloudProvider = Provider<PhotoCloud>((ref) => GoogleDrivePhotoCloud(prefs: ref.watch(prefsProvider)));

final photoSyncProvider = NotifierProvider<PhotoSyncController, PhotoSyncState>(PhotoSyncController.new);

/// Phone preference holding the upload queue (cleared on sign-out).
const kPendingUploadsPref = 'pendingPhotoUploads';

/// Photos that failed [kMaxPhotoAttempts] times, kept aside so they don't block the rest.
const kFailedUploadsPref = 'failedPhotoUploads';

/// Photos on this phone already in Drive: path → Drive file id. A form opened before an
/// upload finished saves the old path back; this turns it into the Drive copy again
/// instead of uploading the photo twice.
const kUploadedPhotosPref = 'uploadedPhotos';

/// Tries before a photo is set aside. Only failures that are the photo's own count
/// (see [photoOwnProblem]); being offline or Drive being full never does.
const kMaxPhotoAttempts = 3;

/// The most uploaded paths remembered (oldest forgotten first).
const _kRememberUploads = 300;

/// True when [e] concerns this one photo, so the queue can move on to the next: the file
/// can't be read, or Drive refused this request. Not when every photo would fail the same
/// way (offline, no permission, Drive full, too many requests, Drive down).
bool photoOwnProblem(Object e) =>
    e is FileSystemException ||
    (e is DriveHttpError && e.status >= 400 && e.status < 500 && e.status != 401 && !e.driveFull && !e.tooFast);

/// Upload queue, kept on the phone so photos survive app restarts and offline days.
class PhotoSyncController extends Notifier<PhotoSyncState> {
  List<PendingUpload> _memoryQueue = [];

  List<PendingUpload> _memoryFailed = [];
  Map<String, String> _memoryUploaded = {};

  @override
  PhotoSyncState build() => PhotoSyncState(pending: _load().length, failed: _loadFailed().length);

  List<PendingUpload> _load() => _loadList(kPendingUploadsPref) ?? [..._memoryQueue];
  List<PendingUpload> _loadFailed() => _loadList(kFailedUploadsPref) ?? [..._memoryFailed];

  List<PendingUpload>? _loadList(String key) {
    final raw = ref.read(prefsProvider)?.getString(key);
    if (raw == null) return null;
    return [for (final m in jsonDecode(raw) as List) PendingUpload.fromJson((m as Map).cast<String, dynamic>())];
  }

  Future<void> _store(List<PendingUpload> q, [List<PendingUpload>? failed]) async {
    final prefs = ref.read(prefsProvider);
    _memoryQueue = [...q];
    await prefs?.setString(kPendingUploadsPref, jsonEncode([for (final p in q) p.toJson()]));
    if (failed != null) {
      _memoryFailed = [...failed];
      await prefs?.setString(kFailedUploadsPref, jsonEncode([for (final p in failed) p.toJson()]));
    }
    state = state.copyWith(pending: q.length, failed: failed?.length);
  }

  Map<String, String> _uploaded() {
    final raw = ref.read(prefsProvider)?.getString(kUploadedPhotosPref);
    return raw == null ? {..._memoryUploaded} : (jsonDecode(raw) as Map).cast<String, String>();
  }

  Future<void> _rememberUploaded(String path, String driveId) async {
    final m = _uploaded()
      ..remove(path)
      ..[path] = driveId;
    while (m.length > _kRememberUploads) {
      m.remove(m.keys.first);
    }
    _memoryUploaded = m;
    await ref.read(prefsProvider)?.setString(kUploadedPhotosPref, jsonEncode(m));
  }

  /// Queue this prescription's on-phone photos for upload, then try straight away.
  /// A photo already in Drive (the form held the old path) only gets its link back.
  Future<void> enqueue(Prescription rx) async {
    if (ref.read(isDemoProvider)) return;
    final q = _load();
    final failed = _loadFailed();
    final uploaded = _uploaded();
    for (final p in rx.localPhotos) {
      final item = PendingUpload(rxId: rx.id, path: p, driveId: uploaded[p]);
      failed.remove(item); // Saved again: give it fresh tries.
      if (!q.contains(item)) q.add(item);
    }
    await _store(q, failed);
    unawaited(_runWhenNumbered(rx));
  }

  /// Puts the photos that kept failing back in the queue, then tries again.
  Future<void> retryFailed() async {
    final failed = _loadFailed();
    if (failed.isNotEmpty) {
      final q = _load();
      for (final f in failed) {
        if (!q.contains(f)) q.add(f.copyWith(attempts: 0));
      }
      await _store(q, const []);
    }
    await run();
  }

  /// Uploads once [rx] has its permanent number (it goes into the Drive file name).
  /// A new prescription gets it about a second after saving when online; offline,
  /// background sync uploads later instead.
  Future<void> _runWhenNumbered(Prescription rx) async {
    if (rx.hasTemporaryNumber) {
      try {
        await ref
            .read(prescriptionRepositoryProvider)
            .watch(rx.id)
            .firstWhere((r) => r == null || !r.hasTemporaryNumber)
            .timeout(const Duration(seconds: 30));
      } catch (_) {
        return; // Still offline: background sync takes over.
      }
      if (!ref.mounted) return; // Signed out meanwhile.
    }
    await run();
  }

  /// Ask for Drive permission (from a button), then upload everything waiting.
  Future<bool> connect() async {
    final ok = await ref.read(photoCloudProvider).connect();
    state = state.copyWith(connected: ok);
    if (ok) await run();
    return ok;
  }

  Future<void> refreshConnection() async {
    if (ref.read(isDemoProvider)) return;
    state = state.copyWith(connected: await ref.read(photoCloudProvider).isConnected());
  }

  /// Uploads queued photos. Safe to call often: does nothing while busy, in demo,
  /// without Drive permission, or offline (items stay queued).
  ///
  /// A photo whose own upload fails is tried again on a later run, and set aside after
  /// [kMaxPhotoAttempts] tries, so it never holds up the photos behind it. A failure that
  /// every photo would hit (offline, Drive full) stops the run; the queue waits as it is.
  Future<void> run() async {
    if (state.busy || ref.read(isDemoProvider)) return;
    var queue = _load();
    if (queue.isEmpty) return;
    final cloud = ref.read(photoCloudProvider);
    if (!await cloud.isConnected()) {
      state = state.copyWith(connected: false);
      return;
    }
    state = state.copyWith(busy: true, connected: true, lastError: () => null);
    final rxRepo = ref.read(prescriptionRepositoryProvider);
    final failed = _loadFailed();
    // Photos of a prescription still waiting for its permanent number stay queued:
    // the number goes into the Drive file name. Background sync numbers it, then
    // runs this again.
    final waiting = <PendingUpload>[];
    // Photos that failed this time: tried again on the next run, after the rest.
    final later = <PendingUpload>[];
    Future<void> save() => _store([...waiting, ...queue, ...later], failed);
    try {
      while (queue.isNotEmpty) {
        var item = queue.first;
        try {
          final rx = await rxRepo.get(item.rxId);
          final file = File(item.path);
          final index = rx?.photoPaths.indexOf(item.path) ?? -1;
          if (rx == null || index < 0 || (item.driveId == null && !await file.exists())) {
            // Prescription deleted, photo removed, or file gone: nothing to upload.
            queue = queue.sublist(1);
            await save();
            continue;
          }
          if (rx.hasTemporaryNumber) {
            waiting.add(item);
            queue = queue.sublist(1);
            continue;
          }
          if (item.driveId == null) {
            final id = await cloud.upload(
              await file.readAsBytes(),
              drivePhotoName(rx.rxNo, rx.date, index + 1),
              customerId: rx.customerId,
              customerFolderName: driveCustomerFolderName(rx.customerName, rx.customerMobile),
            );
            item = item.copyWith(driveId: id);
            queue = [item, ...queue.sublist(1)];
            await save();
            await _rememberUploaded(item.path, id);
            await _keepAsCache(file, id);
          }
          // Only this one entry changes; an edit made during the upload is kept.
          await rxRepo.replacePhoto(item.rxId, item.path, 'drive:${item.driveId}');
          queue = queue.sublist(1);
          await save();
        } catch (e, st) {
          if (!photoOwnProblem(e)) rethrow;
          Telemetry.error(e, st, reason: 'Photo upload failed');
          queue = queue.sublist(1);
          final again = item.copyWith(attempts: item.attempts + 1);
          (again.attempts >= kMaxPhotoAttempts ? failed : later).add(again);
          await save();
        }
      }
    } catch (e, st) {
      dev.log('Photo upload paused; will retry', error: e, name: 'optibook');
      // Visible in `adb logcat` (dev.log is not), to diagnose slow or failed uploads.
      debugPrint('OptiBook photo upload failed: $e\n$st');
      state = state.copyWith(
        lastError: () => switch (e) {
          DriveNotConnected() => null,
          DriveHttpError(driveFull: true) => 'Google Drive is full. Free up space, then tap to try again.',
          _ => 'Upload paused. Will retry when online.',
        },
      );
    } finally {
      await save();
      state = state.copyWith(busy: false);
    }
  }

  /// The original stays on this phone as the cached copy, so no re-download is needed.
  Future<void> _keepAsCache(File original, String fileId) async {
    try {
      final target = await drivePhotoCacheFile(fileId);
      if (!await target.exists()) await original.copy(target.path);
    } catch (_) {}
  }
}

/// Where downloaded Drive photos are cached on the phone.
Future<File> drivePhotoCacheFile(String fileId) async {
  final dir = Directory('${(await getApplicationSupportDirectory()).path}/drive_photos');
  await dir.create(recursive: true);
  return File('${dir.path}/$fileId.jpg');
}

/// A Drive photo as a local file: from cache, or downloaded once. Null if unavailable.
final drivePhotoFileProvider = FutureProvider.family<File?, String>((ref, fileId) async {
  final cached = await drivePhotoCacheFile(fileId);
  if (await cached.exists()) return cached;
  final cloud = ref.read(photoCloudProvider);
  if (!await cloud.isConnected()) return null;
  try {
    await cached.writeAsBytes(await cloud.download(fileId), flush: true);
    return cached;
  } catch (_) {
    return null;
  }
});
