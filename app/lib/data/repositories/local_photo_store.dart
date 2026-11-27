import 'dart:io';

import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';

import 'memory_repositories.dart' show newId;
import 'repositories.dart';

/// Keeps compressed photos in the app's documents folder.
/// Replace with a Firebase Storage implementation when the backend is connected.
class LocalPhotoStore implements PhotoStore {
  @override
  Future<String> store(String pickedPath) async {
    final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/rx_photos');
    await dir.create(recursive: true);
    final target = '${dir.path}/${newId()}.jpg';
    final compressed = await FlutterImageCompress.compressAndGetFile(
      pickedPath,
      target,
      quality: 70,
      minWidth: 1600,
      minHeight: 1600,
    );
    if (compressed != null) return compressed.path;
    // Compression unsupported (e.g. unusual format): keep the original.
    return (await File(pickedPath).copy(target)).path;
  }

  @override
  Future<void> remove(String storedPath) async {
    final f = File(storedPath);
    if (await f.exists()) await f.delete();
  }
}
