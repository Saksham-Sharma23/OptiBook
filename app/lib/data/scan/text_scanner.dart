import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'rx_parser.dart';

/// Reads the words on a photo. ML Kit on the phone: offline, free, and the image
/// never leaves the device.
abstract class TextScanner {
  /// False where scanning isn't available (the web build).
  bool get available;

  Future<List<OcrWord>> read(String imagePath);
}

final textScannerProvider = Provider<TextScanner>((ref) => MlKitTextScanner());

class MlKitTextScanner implements TextScanner {
  @override
  bool get available => !kIsWeb;

  @override
  Future<List<OcrWord>> read(String imagePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final text = await recognizer.processImage(InputImage.fromFilePath(imagePath));
      return [
        for (final block in text.blocks)
          for (final line in block.lines)
            for (final e in line.elements)
              OcrWord(
                e.text,
                left: e.boundingBox.left,
                top: e.boundingBox.top,
                right: e.boundingBox.right,
                bottom: e.boundingBox.bottom,
              ),
      ];
    } finally {
      await recognizer.close();
    }
  }
}

/// Reads the photo at [imagePath] and parses the power from it.
Future<RxScan> scanPrescription(TextScanner scanner, String imagePath) async => parseRx(await scanner.read(imagePath));
