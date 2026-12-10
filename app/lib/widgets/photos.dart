import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clarity.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../data/photos/photo_sync.dart';
import '../data/providers.dart';
import 'common.dart';

/// Shows a prescription photo: a file on this phone, a URL, or `drive:{fileId}`
/// (Google Drive, cached on the phone after the first view).
///
/// A thumbnail is decoded at about the size it's shown, not the camera's full size: a
/// full 12 MP photo takes tens of MB of memory, which stutters lists and can close the
/// app on a budget phone. Only the full-screen viewer passes [fullSize].
class PhotoImage extends ConsumerWidget {
  const PhotoImage(this.path, {super.key, this.fit = BoxFit.cover, this.fullSize = false});
  final String path;
  final BoxFit fit;
  final bool fullSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    Widget placeholder(IconData icon, [String? label]) => ColoredBox(
      color: c.field,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: c.secondary),
            if (label != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(label, textAlign: TextAlign.center, style: inter(11, c.secondary)),
              ),
          ],
        ),
      ),
    );
    final broken = placeholder(Icons.broken_image_outlined, 'Not on this phone');

    Widget build(int? decodeWidth) {
      if (path.startsWith('drive:')) {
        return ref
            .watch(drivePhotoFileProvider(path.substring(6)))
            .when(
              data: (f) => f == null
                  ? placeholder(Icons.cloud_off_outlined, 'Connect Drive')
                  : Image.file(f, fit: fit, cacheWidth: decodeWidth, errorBuilder: (_, _, _) => broken),
              loading: () => placeholder(Icons.cloud_download_outlined),
              error: (_, _) => placeholder(Icons.cloud_off_outlined, 'Offline'),
            );
      }
      if (path.startsWith('http')) {
        return Image.network(path, fit: fit, cacheWidth: decodeWidth, errorBuilder: (_, _, _) => broken);
      }
      return Image.file(File(path), fit: fit, cacheWidth: decodeWidth, errorBuilder: (_, _, _) => broken);
    }

    if (fullSize) return Hero(tag: 'photo:$path', child: build(null));
    return Hero(
      tag: 'photo:$path',
      child: LayoutBuilder(
        builder: (context, box) => build(thumbnailDecodeWidth(box, MediaQuery.devicePixelRatioOf(context))),
      ),
    );
  }
}

/// The width to decode a thumbnail at, in pixels, for a [box] in logical pixels.
/// Only the width can be set without stretching the photo, and a cover-fitted wide photo
/// needs more width than the box, so it allows for up to 2:1; null if the box is unbounded.
int? thumbnailDecodeWidth(BoxConstraints box, double pixelRatio) {
  final sides = [box.maxWidth, box.maxHeight].where((v) => v.isFinite && v > 0);
  if (sides.isEmpty) return null;
  return (sides.reduce(math.max) * pixelRatio * 2).round();
}

void openPhotoViewer(BuildContext context, List<String> paths, int index) {
  Navigator.of(context).push(
    PageRouteBuilder(
      opaque: false,
      transitionDuration: Motion.medium,
      reverseTransitionDuration: Motion.fast,
      pageBuilder: (_, _, _) => _PhotoViewer(paths: paths, initial: index),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ),
  );
}

/// Photos full screen on black: swipe between them, pinch to zoom.
class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({required this.paths, required this.initial});
  final List<String> paths;
  final int initial;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final _pages = PageController(initialPage: widget.initial);
  late int _at = widget.initial;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final many = widget.paths.length > 1;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            PageView.builder(
              controller: _pages,
              itemCount: widget.paths.length,
              onPageChanged: (i) => setState(() => _at = i),
              itemBuilder: (_, i) => InteractiveViewer(
                maxScale: 5,
                child: Center(child: PhotoImage(widget.paths[i], fit: BoxFit.contain, fullSize: true)),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.maybePop(context),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.14),
                        fixedSize: const Size.square(40),
                        minimumSize: const Size.square(40),
                      ),
                      icon: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
                    ),
                    Expanded(
                      child: Text(
                        many ? 'Photo ${_at + 1} of ${widget.paths.length}' : 'Prescription photo',
                        textAlign: TextAlign.center,
                        style: inter(15, Colors.white, weight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 40),
                  ],
                ),
              ),
            ),
            if (many)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < widget.paths.length; i++)
                          AnimatedContainer(
                            duration: Motion.fast,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: i == _at ? 18 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: i == _at ? 0.95 : 0.4),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Horizontal strip of photos with optional add / remove.
class PhotoStrip extends ConsumerStatefulWidget {
  const PhotoStrip({super.key, required this.paths, this.onChanged, this.compact = false});
  final List<String> paths;

  /// Small thumbnails and icon-only camera / gallery buttons, to sit in a row.
  final bool compact;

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
    final c = Clarity.of(context);
    final editable = widget.onChanged != null;
    final compact = widget.compact;
    final size = compact ? 52.0 : 96.0;
    final radius = BorderRadius.circular(compact ? 12 : 14);

    Widget addTile(IconData icon, String label, ImageSource source) => SizedBox(
      width: size,
      height: size,
      child: Tooltip(
        message: label,
        child: Material(
          color: compact ? c.accentSoft : c.field,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: _busy ? null : () => _add(source),
            child: compact
                ? Icon(icon, color: c.accentText, size: 22, semanticLabel: label)
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, color: c.secondary),
                      const SizedBox(height: 6),
                      Text(label, style: inter(13, c.secondary, weight: FontWeight.w500)),
                    ],
                  ),
          ),
        ),
      ),
    );

    if (!editable && widget.paths.isEmpty) {
      return Text('No photo attached', style: inter(15, c.secondary));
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
                        borderRadius: radius,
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
                              width: compact ? 20 : 26,
                              height: compact ? 20 : 26,
                              decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                              child: Icon(Icons.close_rounded, size: compact ? 13 : 16, color: Colors.white),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (_busy)
            SizedBox(
              width: size,
              child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
            ),
        ],
      ),
    );
  }
}
