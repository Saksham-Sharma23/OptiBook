import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../models/prescription.dart';
import '../prefs.dart';
import '../providers.dart';
import 'photo_cloud.dart';

/// A photo taken on this phone that still has to reach Google Drive.
class PendingUpload {
  const PendingUpload({required this.rxId, required this.path});
  final String rxId;
  final String path;

  Map<String, String> toJson() => {'rxId': rxId, 'path': path};
  factory PendingUpload.fromJson(Map<String, dynamic> m) =>
      PendingUpload(rxId: m['rxId'] as String, path: m['path'] as String);

  @override
  bool operator ==(Object other) => other is PendingUpload && other.rxId == rxId && other.path == path;
  @override
  int get hashCode => Object.hash(rxId, path);
}

class PhotoSyncState {
  const PhotoSyncState({this.pending = 0, this.connected, this.busy = false, this.lastError});
  final int pending;

  /// Null until checked.
  final bool? connected;
  final bool busy;
  final String? lastError;

  PhotoSyncState copyWith({int? pending, bool? connected, bool? busy, String? Function()? lastError}) => PhotoSyncState(
        pending: pending ?? this.pending,
        connected: connected ?? this.connected,
        busy: busy ?? this.busy,
        lastError: lastError != null ? lastError() : this.lastError,
      );
}

final photoCloudProvider = Provider<PhotoCloud>((ref) => GoogleDrivePhotoCloud(prefs: ref.watch(prefsProvider)));

final photoSyncProvider = NotifierProvider<PhotoSyncController, PhotoSyncState>(PhotoSyncController.new);

/// Phone preference holding the upload queue (cleared on sign-out).
const kPendingUploadsPref = 'pendingPhotoUploads';

/// Upload queue, kept on the phone so photos survive app restarts and offline days.
class PhotoSyncController extends Notifier<PhotoSyncState> {
  List<PendingUpload> _memoryQueue = [];

  @override
  PhotoSyncState build() => PhotoSyncState(pending: _load().length);

  List<PendingUpload> _load() {
    final raw = ref.read(prefsProvider)?.getString(kPendingUploadsPref);
    if (raw == null) return [..._memoryQueue];
    return [for (final m in jsonDecode(raw) as List) PendingUpload.fromJson((m as Map).cast<String, dynamic>())];
  }

  Future<void> _store(List<PendingUpload> q) async {
    _memoryQueue = [...q];
    await ref.read(prefsProvider)?.setString(kPendingUploadsPref, jsonEncode([for (final p in q) p.toJson()]));
    state = state.copyWith(pending: q.length);
  }

  /// Queue this prescription's on-phone photos for upload, then try straight away.
  Future<void> enqueue(Prescription rx) async {
    if (ref.read(isDemoProvider)) return;
    final q = _load();
    for (final p in rx.localPhotos) {
      final item = PendingUpload(rxId: rx.id, path: p);
      if (!q.contains(item)) q.add(item);
    }
    await _store(q);
    unawaited(_runWhenNumbered(rx));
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
    // Photos of a prescription still waiting for its permanent number stay queued:
    // the number goes into the Drive file name. Background sync numbers it, then
    // runs this again.
    final waiting = <PendingUpload>[];
    try {
      while (queue.isNotEmpty) {
        final item = queue.first;
        final rx = await rxRepo.get(item.rxId);
        final file = File(item.path);
        final index = rx?.photoPaths.indexOf(item.path) ?? -1;
        if (rx == null || index < 0 || !await file.exists()) {
          // Prescription deleted, photo removed, or file gone: nothing to upload.
          queue = queue.sublist(1);
          await _store([...waiting, ...queue]);
          continue;
        }
        if (rx.hasTemporaryNumber) {
          waiting.add(item);
          queue = queue.sublist(1);
          continue;
        }
        final id = await cloud.upload(
          await file.readAsBytes(),
          drivePhotoName(rx.rxNo, rx.date, index + 1),
          customerId: rx.customerId,
          customerFolderName: driveCustomerFolderName(rx.customerName, rx.customerMobile),
        );
        await _keepAsCache(file, id);
        final paths = [...rx.photoPaths]..[index] = 'drive:$id';
        await rxRepo.save(rx.copyWith(photoPaths: paths));
        queue = queue.sublist(1);
        await _store([...waiting, ...queue]);
      }
    } catch (e, st) {
      dev.log('Photo upload paused; will retry', error: e, name: 'optibook');
      // Visible in `adb logcat` (dev.log is not), to diagnose slow or failed uploads.
      debugPrint('OptiBook photo upload failed: $e\n$st');
      state = state.copyWith(lastError: () => e is DriveNotConnected ? null : 'Upload paused. Will retry when online.');
    } finally {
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
