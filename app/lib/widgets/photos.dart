import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/motion.dart';
import '../core/theme.dart';
import '../data/photos/photo_sync.dart';
import '../data/providers.dart';
import 'common.dart';

/// Shows a prescription photo: a file on this phone, a URL, or `drive:{fileId}`
/// (Google Drive, cached on the phone after the first view).
class PhotoImage extends ConsumerWidget {
  const PhotoImage(this.path, {super.key, this.fit = BoxFit.cover});
  final String path;
  final BoxFit fit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    Widget placeholder(IconData icon, [String? label]) => ColoredBox(
          color: t.surfaceMuted,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: t.textTertiary),
                if (label != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(label, textAlign: TextAlign.center, style: context.text.bodySmall?.copyWith(fontSize: 11)),
                  ),
              ],
            ),
          ),
        );
    final broken = placeholder(Icons.broken_image_outlined, 'Not on this phone');

    final Widget image;
    if (path.startsWith('drive:')) {
      image = ref.watch(drivePhotoFileProvider(path.substring(6))).when(
            data: (f) => f == null
                ? placeholder(Icons.cloud_off_outlined, 'Connect Drive')
                : Image.file(f, fit: fit, errorBuilder: (_, _, _) => broken),
            loading: () => placeholder(Icons.cloud_download_outlined),
            error: (_, _) => placeholder(Icons.cloud_off_outlined, 'Offline'),
          );
    } else if (path.startsWith('http')) {
      image = Image.network(path, fit: fit, errorBuilder: (_, _, _) => broken);
    } else {
      image = Image.file(File(path), fit: fit, errorBuilder: (_, _, _) => broken);
    }
    return Hero(tag: 'photo:$path', child: image);
  }
}

void openPhotoViewer(BuildContext context, List<String> paths, int index) {
  Navigator.of(context).push(PageRouteBuilder(
    opaque: false,
    transitionDuration: Motion.medium,
    reverseTransitionDuration: Motion.fast,
    pageBuilder: (_, _, _) => _PhotoViewer(paths: paths, initial: index),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  ));
}

class _PhotoViewer extends StatelessWidget {
  const _PhotoViewer({required this.paths, required this.initial});
  final List<String> paths;
  final int initial;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('Prescription photo', style: context.text.titleMedium?.copyWith(color: Colors.white)),
      ),
      body: PageView.builder(
        controller: PageController(initialPage: initial),
        itemCount: paths.length,
        itemBuilder: (_, i) => InteractiveViewer(
          maxScale: 5,
          child: Center(child: PhotoImage(paths[i], fit: BoxFit.contain)),
        ),
      ),
    );
  }
}

/// Horizontal strip of photos with optional add / remove.
class PhotoStrip extends ConsumerStatefulWidget {
  const PhotoStrip({super.key, required this.paths, this.onChanged});
  final List<String> paths;

  /// Null makes the strip read-only.
  final ValueChanged<List<String>>? onChanged;

  @override
  ConsumerState<PhotoStrip> createState() => _PhotoStripState();
}

class _PhotoStripState extends ConsumerState<PhotoStrip> {
  bool _busy = false;

  /// Matches the security rules' limit on photoPaths.
  static const _maxPhotos = 20;

  Future<void> _add(ImageSource source) async {
    if (widget.paths.length >= _maxPhotos) {
      toast(context, 'Up to $_maxPhotos photos per prescription');
      return;
    }
    final picked = await ImagePicker().pickImage(source: source, imageQuality: 90);
    if (picked == null) return;
    setState(() => _busy = true);
    try {
      final stored = await ref.read(photoStoreProvider).store(picked.path);
      Motion.confirm();
      widget.onChanged!([...widget.paths, stored]);
    } catch (e) {
      if (mounted) toast(context, 'Could not save the photo. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final editable = widget.onChanged != null;
    const size = 96.0;

    Widget addTile(IconData icon, String label, ImageSource source) => SizedBox(
          width: size,
          height: size,
          child: Material(
            color: t.surfaceMuted,
            borderRadius: BorderRadius.circular(Radii.md),
            child: InkWell(
              borderRadius: BorderRadius.circular(Radii.md),
              onTap: _busy ? null : () => _add(source),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: t.textSecondary),
                  const SizedBox(height: 6),
                  Text(label, style: context.text.labelMedium),
                ],
              ),
            ),
          ),
        );

    if (!editable && widget.paths.isEmpty) {
      return Text('No photo attached', style: context.text.bodyMedium);
    }

    return SizedBox(
      height: size,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          if (editable) ...[
            addTile(Icons.photo_camera_outlined, 'Camera', ImageSource.camera),
            const SizedBox(width: Space.sm),
            addTile(Icons.photo_library_outlined, 'Gallery', ImageSource.gallery),
            const SizedBox(width: Space.sm),
          ],
          for (var i = 0; i < widget.paths.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: Space.sm),
              child: FadeSlideIn(
                key: ValueKey(widget.paths[i]),
                offset: 0,
                child: Stack(
                  children: [
                    GestureDetector(
                      onTap: () => openPhotoViewer(context, widget.paths, i),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(Radii.md),
                        child: SizedBox(width: size, height: size, child: PhotoImage(widget.paths[i])),
                      ),
                    ),
                    if (editable)
                      Positioned(
                        right: 4,
                        top: 4,
                        child: Semantics(
                          button: true,
                          label: 'Remove photo',
                          child: GestureDetector(
                            onTap: () => widget.onChanged!([...widget.paths]..removeAt(i)),
                            child: Container(
                              width: 26,
                              height: 26,
                              decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                              child: const Icon(Icons.close_rounded, size: 16, color: Colors.white),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (_busy)
            const SizedBox(width: size, child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
        ],
      ),
    );
  }
}
