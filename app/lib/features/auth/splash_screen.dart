import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

/// Shown briefly while a saved sign-in is restored.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: t.accent, borderRadius: BorderRadius.circular(Radii.lg)),
              child: Icon(Icons.remove_red_eye_outlined, color: t.onAccent, size: 28),
            ),
            const SizedBox(height: Space.xl),
            const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
          ],
        ),
      ),
    );
  }
}
