import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clarity.dart';
import '../data/prefs.dart';

/// How the floating bottom bar is drawn.
enum NavBarStyle {
  solid('Solid'),
  blur('Blur');

  const NavBarStyle(this.label);
  final String label;
}

const _kNavBarStylePref = 'navBarStyle';

/// The bottom bar's look. Saved on the phone, like the theme.
final navBarStyleProvider = NotifierProvider<NavBarStyleNotifier, NavBarStyle>(NavBarStyleNotifier.new);

class NavBarStyleNotifier extends Notifier<NavBarStyle> {
  @override
  NavBarStyle build() {
    final saved = ref.watch(prefsProvider)?.getString(_kNavBarStylePref);
    // 'glass' was an earlier option (liquid glass), now drawn as blur.
    if (saved == 'glass') return NavBarStyle.blur;
    return NavBarStyle.values.firstWhere((s) => s.name == saved, orElse: () => NavBarStyle.solid);
  }

  Future<void> set(NavBarStyle s) async {
    state = s;
    await ref.read(prefsProvider)?.setString(_kNavBarStylePref, s.name);
  }
}

/// The pill behind the bottom bar's buttons, in the chosen [NavBarStyle].
class NavBarSurface extends ConsumerWidget {
  const NavBarSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final style = ref.watch(navBarStyleProvider);
    const shape = StadiumBorder();

    if (style == NavBarStyle.solid) {
      final c = Clarity.of(context);
      return DecoratedBox(
        decoration: ShapeDecoration(
          color: c.surface,
          shape: StadiumBorder(
            side: BorderSide(color: c.ink.withValues(alpha: dark ? 0.08 : 0.05)),
          ),
          shadows: [
            BoxShadow(
              color: c.shadow.withValues(alpha: dark ? 0.4 : 0.12),
              blurRadius: 30,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipPath(
          clipper: const ShapeBorderClipper(shape: shape),
          child: child,
        ),
      );
    }

    // Frosted glass: a light rim and a top sheen are what make it read as
    // glass rather than a blurry box.
    final rim = Colors.white.withValues(alpha: dark ? 0.12 : 0.5);
    final sheen = Colors.white.withValues(alpha: dark ? 0.05 : 0.05);
    final tint = Colors.white.withValues(alpha: dark ? 0.05 : 0.05);
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        shadows: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.4 : 0.1),
            blurRadius: 32,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipPath(
        clipper: const ShapeBorderClipper(shape: shape),
        child: BackdropFilter(
          filter: _frost,
          // Tint and rim, then the top sheen over them: a decoration takes a
          // colour or a gradient, not both.
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: tint,
              shape: StadiumBorder(side: BorderSide(color: rim)),
            ),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: shape,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.center,
                  colors: [sheen, sheen.withValues(alpha: 0)],
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// A strong blur, with saturation lifted so the colours behind glow through
/// instead of averaging to grey.
final ui.ImageFilter _frost = ui.ImageFilter.compose(
  outer: const ui.ColorFilter.matrix(_saturate150),
  inner: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10, tileMode: TileMode.mirror),
);

/// Saturation × 1.5 (Rec. 709 luma weights).
const _saturate150 = <double>[
  1.3937, -0.3576, -0.0361, 0, 0, //
  -0.1063, 1.1424, -0.0361, 0, 0, //
  -0.1063, -0.3576, 1.4639, 0, 0, //
  0, 0, 0, 1, 0,
];
