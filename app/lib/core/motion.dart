import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Motion tokens: one rhythm for the whole app.
class Motion {
  static const fast = Duration(milliseconds: 150);
  static const medium = Duration(milliseconds: 240);
  static const slow = Duration(milliseconds: 360);
  static const enter = Curves.easeOutCubic;
  static const exit = Curves.easeInCubic;
  static const stagger = Duration(milliseconds: 35);

  /// True when the user asked the OS to reduce animations.
  static bool reduced(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  static void tick() => HapticFeedback.selectionClick();
  static void confirm() => HapticFeedback.lightImpact();
}

/// Fades and lifts its child in once, after [index] × stagger.
/// Only the first few items of a list stagger; the rest appear together.
///
/// Only when the list is first shown (scrolled to the top): a lazily built row that
/// scrolls back into view appears at once, instead of popping in again mid-scroll.
/// Rows far down a list never animate.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({super.key, required this.child, this.index = 0, this.offset = 10});
  final Widget child;
  final int index;
  final double offset;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Motion.slow);
  late final Animation<double> _a = CurvedAnimation(parent: _c, curve: Motion.enter);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final scroll = Scrollable.maybeOf(context)?.position;
    final scrolled = scroll != null && scroll.hasPixels && scroll.pixels > 1;
    if (Motion.reduced(context) || scrolled || widget.index > 12) {
      _c.value = 1;
      return;
    }
    final delay = Motion.stagger * widget.index.clamp(0, 8);
    Future.delayed(delay, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _a,
      child: widget.child,
      builder: (_, child) => Opacity(
        opacity: _a.value,
        child: Transform.translate(offset: Offset(0, widget.offset * (1 - _a.value)), child: child),
      ),
    );
  }
}

/// Tappable surface with a subtle press-down scale (0.98) and ripple.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.semanticLabel,
  });
  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius borderRadius;
  final String? semanticLabel;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && widget.onTap != null) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final scale = _down && !Motion.reduced(context) ? 0.98 : 1.0;
    return Semantics(
      button: widget.onTap != null,
      label: widget.semanticLabel,
      child: AnimatedScale(
        scale: scale,
        duration: Motion.fast,
        curve: Motion.enter,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: widget.borderRadius,
            onTap: widget.onTap,
            onTapDown: (_) => _set(true),
            onTapUp: (_) => _set(false),
            onTapCancel: () => _set(false),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Animates between number values (e.g. totals) instead of snapping.
class AnimatedNumber extends StatelessWidget {
  const AnimatedNumber({super.key, required this.value, required this.format, this.style});
  final double value;
  final String Function(double) format;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (Motion.reduced(context)) return Text(format(value), style: style);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value),
      duration: Motion.slow,
      curve: Motion.enter,
      builder: (_, v, _) => Text(format(v.roundToDouble()), style: style),
    );
  }
}
