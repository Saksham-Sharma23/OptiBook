import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/models/bill.dart';
import 'package:optibook/data/models/prescription.dart';
import 'package:optibook/data/photos/photo_cloud.dart';
import 'package:optibook/data/photos/photo_sync.dart';
import 'package:optibook/data/prefs.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/data/repositories/firestore_repositories.dart';
import 'package:optibook/data/session.dart';
import 'package:shared_preferences/shared_preferences.dart';

const session = ShopSession(shopId: 'shopA', uid: 'owner1');
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

/// Drive stand-in: records uploads, can be "disconnected" or made to fail.
class FakePhotoCloud implements PhotoCloud {
  bool connected = false;
  bool failUploads = false;

  /// Makes one photo's upload fail with the error returned (null: upload it).
  Object? Function(String fileName)? failWith;

  /// Runs while a photo is uploading, to change things meanwhile.
  Future<void> Function()? whileUploading;
  final uploads = <String, Uint8List>{};
  final names = <String>[];
  final folders = <String>[];
  final folderIds = <String>[];

  @override
  Future<bool> isConnected() async => connected;

  @override
  Future<bool> connect() async => connected = true;

  @override
  String? get connectProblem => null;

  @override
  Future<String> upload(
    Uint8List bytes,
    String fileName, {
    required String customerId,
    required String customerFolderName,
  }) async {
    if (failUploads) throw const SocketException('offline');
    if (failWith?.call(fileName) case final e?) throw e;
    await whileUploading?.call();
    final id = 'file${uploads.length + 1}';
    uploads[id] = bytes;
    names.add(fileName);
    folders.add(customerFolderName);
    folderIds.add(customerId);
    return id;
  }

  @override
  Future<Uint8List> download(String fileId) async => uploads[fileId]!;

  @override
  Future<String> uploadFile(
    Uint8List bytes,
    String fileName, {
    required String mimeType,
    String folder = 'Exports',
  }) async {
    final id = 'file${uploads.length + 1}';
    uploads[id] = bytes;
    names.add(fileName);
    folders.add(folder);
    return id;
  }
}

void main() {
  group('Temporary numbers', () {
    test('are recognised', () {
      expect(isTemporaryNumber('INV-T-7F3K'), isTrue);
      expect(isTemporaryNumber('RX-T-AB2C'), isTrue);
      expect(isTemporaryNumber('INV-0042'), isFalse);
      expect(isTemporaryNumber('TEST-0001'), isFalse);
    });

    test('are replaced with the next permanent number once online', () async {
      final db = FakeFirebaseFirestore();
      final bills = FirestoreBillRepository(db, session);
      await db.doc('shops/shopA').set({'billPrefix': 'INV', 'rxPrefix': 'RX'});
      await db.doc('shops/shopA/counters/bill').set({'value': 5});
      // Two bills saved offline with temporary numbers, one normal bill.
      await db.doc('shops/shopA/bills/t1').set({..._bill('INV-T-AAAA').toMap(), 'numberPending': true});
      await db.doc('shops/shopA/bills/t2').set({..._bill('INV-T-BBBB').toMap(), 'numberPending': true});
      await db.doc('shops/shopA/bills/ok').set({..._bill('INV-0005').toMap(), 'numberPending': false});

      expect(await bills.finalizePendingNumbers(), 2);
      final t1 = (await bills.get('t1'))!.billNo;
      final t2 = (await bills.get('t2'))!.billNo;
      expect({t1, t2}, {'INV-0006', 'INV-0007'});
      expect((await bills.get('ok'))!.billNo, 'INV-0005');
      expect((await db.doc('shops/shopA/counters/bill').get())['value'], 7);
      expect((await db.doc('shops/shopA/bills/t1').get())['numberPending'], isFalse);

      // Running again changes nothing.
      expect(await bills.finalizePendingNumbers(), 0);
    });

    test('prescriptions use their own counter and prefix', () async {
      final db = FakeFirebaseFirestore();
      final rxs = FirestorePrescriptionRepository(db, session);
      await db.doc('shops/shopA').set({'rxPrefix': 'EYE', 'billPrefix': 'INV'});
      await db.doc('shops/shopA/prescriptions/p1').set({..._rx('EYE-T-CCCC').toMap(), 'numberPending': true});
      expect(await rxs.finalizePendingNumbers(), 1);
      expect((await rxs.get('p1'))!.rxNo, 'EYE-0001');
    });
  });

  group('Photo upload queue', () {
    late FakeFirebaseFirestore db;
    late FakePhotoCloud cloud;
    late ProviderContainer c;
    late File photo;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      db = FakeFirebaseFirestore();
      cloud = FakePhotoCloud();
      c = ProviderContainer(
        overrides: [
          firestoreProvider.overrideWithValue(db),
          prefsProvider.overrideWithValue(prefs),
          photoCloudProvider.overrideWithValue(cloud),
        ],
      );
      addTearDown(c.dispose);
      c.read(sessionProvider.notifier).signIn(session);
      final dir = await Directory.systemTemp.createTemp('optibook_test');
      addTearDown(() => dir.delete(recursive: true));
      photo = File('${dir.path}/slip.jpg')..writeAsBytesSync([1, 2, 3, 4]);
    });

    Future<Prescription> saveRxWithPhoto() async {
      final saved = await c.read(prescriptionRepositoryProvider).save(_rx('', photos: [photo.path]));
      await settle();
      return saved;
    }

    test('waits for Drive, then uploads and points the prescription at the Drive file', () async {
      final rx = await saveRxWithPhoto();
      await c.read(photoSyncProvider.notifier).enqueue(rx);
      await settle();
      expect(c.read(photoSyncProvider).pending, 1, reason: 'Drive not connected yet');
      expect(c.read(photoSyncProvider).connected, isFalse);
      expect(cloud.uploads, isEmpty);

      await c.read(photoSyncProvider.notifier).connect();
      await settle();
      expect(cloud.uploads.keys, ['file1']);
      expect(cloud.names.single, 'RX-0001 · 27 Nov 2026 · 1.jpg');
      expect(cloud.folders.single, 'Ramesh Kumar (9876543210)', reason: 'one Drive folder per customer');
      expect(cloud.folderIds.single, 'c1');
      expect(c.read(photoSyncProvider).pending, 0);
      final updated = await c.read(prescriptionRepositoryProvider).get(rx.id);
      expect(updated!.photoPaths, ['drive:file1']);
      expect(updated.localPhotos, isEmpty);
    });

    test('a failed upload stays queued and survives a restart', () async {
      cloud.connected = true;
      cloud.failUploads = true;
      final rx = await saveRxWithPhoto();
      await c.read(photoSyncProvider.notifier).enqueue(rx);
      await settle();
      expect(c.read(photoSyncProvider).pending, 1);
      expect(c.read(photoSyncProvider).lastError, isNotNull);

      final prefs = c.read(prefsProvider)!;
      final saved = jsonDecode(prefs.getString('pendingPhotoUploads')!) as List;
      expect(saved.single['rxId'], rx.id);

      cloud.failUploads = false;
      await c.read(photoSyncProvider.notifier).run();
      expect(c.read(photoSyncProvider).pending, 0);
    });

    test('a photo removed from the prescription before upload is skipped', () async {
      final rx = await saveRxWithPhoto();
      await c.read(photoSyncProvider.notifier).enqueue(rx);
      await settle();
      await c.read(prescriptionRepositoryProvider).save(rx.copyWith(photoPaths: const []));
      await settle();

      cloud.connected = true;
      await c.read(photoSyncProvider.notifier).run();
      expect(cloud.uploads, isEmpty);
      expect(c.read(photoSyncProvider).pending, 0);
    });

    // M1: the upload used to save the whole prescription back, undoing edits made meanwhile.
    test('an edit made while the photo uploads is kept', () async {
      final rx = await saveRxWithPhoto();
      final repo = c.read(prescriptionRepositoryProvider);
      cloud.connected = true;
      cloud.whileUploading = () async {
        final now = await repo.get(rx.id);
        await repo.save(now!.copyWith(remarks: 'Anti-glare'));
        await settle();
      };
      await c.read(photoSyncProvider.notifier).enqueue(rx);
      for (var i = 0; i < 50 && (c.read(photoSyncProvider).busy || c.read(photoSyncProvider).pending > 0); i++) {
        await settle();
      }

      final updated = await repo.get(rx.id);
      expect(updated!.photoPaths, ['drive:file1']);
      expect(updated.remarks, 'Anti-glare', reason: 'only the photo entry was changed');
    });

    // M1: a form opened before the upload finished saves the phone's path back.
    test('saving an old copy after the upload relinks the Drive photo, never uploads it twice', () async {
      final rx = await saveRxWithPhoto();
      final repo = c.read(prescriptionRepositoryProvider);
      final staleCopy = (await repo.get(rx.id))!;
      cloud.connected = true;
      await c.read(photoSyncProvider.notifier).enqueue(rx);
      await settle();
      expect((await repo.get(rx.id))!.photoPaths, ['drive:file1']);

      await repo.save(staleCopy.copyWith(notes: 'Edited in a form opened earlier'));
      await settle();
      expect((await repo.get(rx.id))!.photoPaths, [photo.path]);
      await c.read(photoSyncProvider.notifier).enqueue(staleCopy);
      await settle();

      expect(cloud.uploads, hasLength(1), reason: 'the photo is already in Drive');
      final now = (await repo.get(rx.id))!;
      expect(now.photoPaths, ['drive:file1']);
      expect(now.notes, 'Edited in a form opened earlier');
      expect(c.read(photoSyncProvider).pending, 0);
    });

    // M2: one photo Drive keeps refusing used to block every photo behind it.
    test('a photo that keeps failing is set aside; the others still upload', () async {
      final first = await saveRxWithPhoto();
      final other = File('${photo.parent.path}/other.jpg')..writeAsBytesSync([5, 6]);
      final second = await c.read(prescriptionRepositoryProvider).save(_rx('', photos: [other.path]));
      await settle();
      final sync = c.read(photoSyncProvider.notifier);
      cloud.failWith = (name) => name.startsWith('RX-0001') ? DriveHttpError(400, 'Bad request') : null;

      await sync.enqueue(first);
      await sync.enqueue(second);
      await settle();
      cloud.connected = true;
      await sync.run();
      expect(cloud.names, ['RX-0002 · 27 Nov 2026 · 1.jpg'], reason: 'the second photo isn’t held up');
      expect((await c.read(prescriptionRepositoryProvider).get(second.id))!.photoPaths, ['drive:file1']);
      expect(c.read(photoSyncProvider).pending, 1, reason: 'the first gets more tries');

      for (var i = 1; i < kMaxPhotoAttempts; i++) {
        await sync.run();
      }
      expect(c.read(photoSyncProvider).pending, 0);
      expect(c.read(photoSyncProvider).failed, 1);

      cloud.failWith = null;
      await sync.retryFailed();
      expect(c.read(photoSyncProvider).failed, 0);
      expect(cloud.uploads, hasLength(2));
      expect((await c.read(prescriptionRepositoryProvider).get(first.id))!.photoPaths, ['drive:file2']);
    });

    test('a full Drive pauses the whole queue and says so; no photo is set aside', () async {
      final rx = await saveRxWithPhoto();
      cloud.connected = true;
      cloud.failWith = (_) => DriveHttpError(403, '{"error":{"errors":[{"reason":"storageQuotaExceeded"}]}}');
      for (var i = 0; i < kMaxPhotoAttempts + 1; i++) {
        await c.read(photoSyncProvider.notifier).enqueue(rx);
        await settle();
      }
      expect(c.read(photoSyncProvider).pending, 1);
      expect(c.read(photoSyncProvider).failed, 0);
      expect(c.read(photoSyncProvider).lastError, contains('Drive is full'));
    });

    test('which failures belong to one photo', () {
      expect(photoOwnProblem(DriveHttpError(400, 'bad')), isTrue);
      expect(photoOwnProblem(const FileSystemException('unreadable')), isTrue);
      expect(photoOwnProblem(DriveHttpError(401, 'expired')), isFalse);
      expect(photoOwnProblem(DriveHttpError(403, 'userRateLimitExceeded')), isFalse);
      expect(photoOwnProblem(DriveHttpError(429, '')), isFalse);
      expect(photoOwnProblem(DriveHttpError(503, '')), isFalse);
      expect(photoOwnProblem(const SocketException('offline')), isFalse);
      expect(photoOwnProblem(const DriveNotConnected()), isFalse);
    });

    test('demo mode never queues uploads', () async {
      c.read(sessionProvider.notifier).signOut();
      await c.read(photoSyncProvider.notifier).enqueue(_rx('RX-0001', photos: [photo.path]).copyWithId('x'));
      expect(c.read(photoSyncProvider).pending, 0);
    });
  });

  group('Drive upload format', () {
    test('multipart body holds metadata then the image bytes', () {
      final body = buildMultipartRelated(
        metadata: {
          'name': 'a.jpg',
          'parents': ['folder1'],
        },
        bytes: Uint8List.fromList([9, 8, 7]),
        boundary: 'XYZ',
      );
      final text = latin1.decode(body);
      expect(text, startsWith('--XYZ\r\nContent-Type: application/json'));
      expect(text, contains('"parents":["folder1"]'));
      expect(text, contains('Content-Type: image/jpeg\r\n\r\n'));
      expect(text, endsWith('\r\n--XYZ--'));
      expect(body.sublist(body.length - 3 - '\r\n--XYZ--'.length, body.length - '\r\n--XYZ--'.length), [9, 8, 7]);
    });

    test('folder and file names are readable and safe', () {
      expect(driveCustomerFolderName('Ramesh / Kumar', '9876543210'), 'Ramesh Kumar (9876543210)');
      expect(driveCustomerFolderName('  ', ''), 'Customer');
      expect(drivePhotoName('RX-0042', DateTime(2026, 1, 5), 2), 'RX-0042 · 5 Jan 2026 · 2.jpg');
    });

    test('Drive query values escape quotes', () {
      expect(driveQueryValue("D'Souza"), r"D\'Souza");
    });
  });
}

Bill _bill(String no) => Bill(
  id: '',
  billNo: no,
  customerId: 'c1',
  customerName: 'Ramesh Kumar',
  customerMobile: '9876543210',
  date: DateTime(2026, 11, 27),
  items: const [BillItem(name: 'Frame', rate: 1000)],
);

Prescription _rx(String no, {List<String> photos = const []}) => Prescription(
  id: '',
  rxNo: no,
  customerId: 'c1',
  customerName: 'Ramesh Kumar',
  customerMobile: '9876543210',
  date: DateTime(2026, 11, 27),
  right: const EyePower(sph: -1.25),
  photoPaths: photos,
);

extension on Prescription {
  Prescription copyWithId(String id) => Prescription.fromMap(id, toMap());
}
