import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/models/prescription.dart';
import '../data/scan/rx_parser.dart';
import '../data/scan/text_scanner.dart';
import 'common.dart';
import '../core/telemetry.dart';

/// A photo of a prescription slip and what was read from it.
typedef ScannedSlip = ({RxScan scan, String path});

/// Takes or picks a photo and returns its path (null if cancelled). Replaced in tests.
final slipPhotoPickerProvider = Provider<Future<String?> Function(ImageSource source)>(
  // Full quality: small print reads better.
  (ref) =>
      (source) async => (await ImagePicker().pickImage(source: source, imageQuality: 95))?.path,
);

/// Asks for a photo of the slip (camera or gallery) and reads the power from it on
/// the phone. Null if the person cancels or the photo can't be read.
Future<ScannedSlip?> pickAndScan(BuildContext context, WidgetRef ref) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (ctx) {
      final t = ctx.tokens;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Scan prescription', style: ctx.text.titleLarge),
              const SizedBox(height: Space.xs),
              Text(
                'Works best with printed slips: hold the phone straight above it, in good light. '
                'Read on this phone; the photo is not sent anywhere.',
                style: ctx.text.bodyMedium,
              ),
              const SizedBox(height: Space.lg),
              Group(
                children: [
                  GroupRow(
                    leading: Icon(Icons.photo_camera_outlined, color: t.textSecondary),
                    title: 'Take a photo',
                    chevron: true,
                    onTap: () => Navigator.pop(ctx, ImageSource.camera),
                  ),
                  GroupRow(
                    leading: Icon(Icons.photo_library_outlined, color: t.textSecondary),
                    title: 'Choose from gallery',
                    chevron: true,
                    onTap: () => Navigator.pop(ctx, ImageSource.gallery),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  if (source == null || !context.mounted) return null;
  final picked = await ref.read(slipPhotoPickerProvider)(source);
  if (picked == null || !context.mounted) return null;

  final navigator = Navigator.of(context, rootNavigator: true);
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: Space.lg),
              Expanded(child: Text('Reading the prescription…')),
            ],
          ),
        ),
      ),
    ),
  );
  try {
    final scan = await scanPrescription(ref.read(textScannerProvider), picked);
    return (scan: scan, path: picked);
  } catch (e) {
    Telemetry.error(e, null, reason: 'Scan failed');
    if (context.mounted) toast(context, 'Couldn’t read this photo. Please enter the power by hand.');
    return null;
  } finally {
    navigator.pop();
  }
}

/// [current] with the values the scan found for this eye ('right' / 'left') put in.
/// A scanned CYL brings its AXIS (or none), so an old axis never sticks to a new cylinder.
EyePower mergeScan(EyePower current, RxScan scan, String eye) {
  final got = eye == 'right' ? scan.right : scan.left;
  bool has(String f) => scan.filled.contains('$eye.$f');
  return current.copyWith(
    sph: has('sph') ? () => got.sph : null,
    cyl: has('cyl') ? () => got.cyl : null,
    axis: has('cyl') || has('axis') ? () => got.axis : null,
    add: has('add') ? () => got.add : null,
    va: has('va') ? got.va : null,
  );
}

/// The highlighted keys left once [before] became [after] for [eye]: editing a
/// scanned value means the person has checked it.
Set<String> uncheckEdited(Set<String> keys, String eye, EyePower before, EyePower after) => {
  for (final k in keys)
    if (!(k == '$eye.sph' && before.sph != after.sph ||
        k == '$eye.cyl' && before.cyl != after.cyl ||
        k == '$eye.axis' && before.axis != after.axis ||
        k == '$eye.add' && before.add != after.add))
      k,
};

/// Says what came from the photo, and what to look at.
class ScanNote extends StatelessWidget {
  const ScanNote({super.key, required this.scan});
  final RxScan scan;

  @override
  Widget build(BuildContext context) {
    final n = scan.powerCount;
    final extras = [
      if (scan.filled.any((k) => k.endsWith('.va'))) 'vision',
      if (scan.filled.any((k) => k.startsWith('ipd'))) 'IPD',
    ];
    final parts = [
      'Filled $n value${n == 1 ? '' : 's'}${extras.isEmpty ? '' : ' and ${extras.join(' and ')}'} from the photo. '
          'Check each highlighted box against the slip.',
      if (scan.doubtful.isNotEmpty) 'Couldn’t read: ${scan.doubtful.join(', ')}.',
    ];
    return Note(icon: Icons.document_scanner_outlined, tone: 'warning', text: parts.join(' '));
  }
}
