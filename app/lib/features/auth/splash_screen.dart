import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';

/// Shown briefly while a saved sign-in is restored. It continues Android's own
/// launch screen (the brand ink with the mark in the middle, see
/// android/app/src/main/res), so the mark stays put and the name and a quiet
/// spinner fade in under it.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  /// The width of the spectacles on Android's launch screen (0.6 of its 288dp
  /// icon), so they don't jump when this screen takes over.
  static const markWidth = 173.0;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Brand.ink,
        body: Stack(
          children: [
            const Center(child: OptiBookMark(width: markWidth)),
            Align(
              alignment: const Alignment(0, 0.42),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeOut,
                builder: (_, v, child) => Opacity(opacity: v, child: child),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('OptiBook', style: inter(22, Colors.white, weight: FontWeight.w600, spacing: -0.5)),
                    const SizedBox(height: 22),
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white.withValues(alpha: 0.45),
                        semanticsLabel: 'Loading',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
