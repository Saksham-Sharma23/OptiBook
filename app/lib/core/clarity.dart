import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// The redesign's colours ("Clarity"). Screens move to it one at a time; the
/// rest keep [AppTokens] until they are redesigned too.
///
/// Ink and white carry everything. Sapphire is for actions only. Green means
/// paid, red means due, amber means waiting.
@immutable
class Clarity {
  const Clarity._({
    required this.ground,
    required this.surface,
    required this.field,
    required this.track,
    required this.hairline,
    required this.ink,
    required this.onInk,
    required this.secondary,
    required this.accent,
    required this.onAccent,
    required this.accentText,
    required this.accentSoft,
    required this.paid,
    required this.due,
    required this.dueSoft,
    required this.waiting,
    required this.waitingSoft,
    required this.shadow,
  });

  /// The page behind everything.
  final Color ground;

  /// Cards, sheets and grouped rows.
  final Color surface;

  /// Text fields and tiles that sit on a [surface].
  final Color field;

  /// The trough of a segmented control.
  final Color track;

  /// Dividers between grouped rows.
  final Color hairline;

  /// Main text, and the fill of the strongest button.
  final Color ink;
  final Color onInk;

  /// Supporting text. Passes 4.5:1 on [ground] and [surface].
  final Color secondary;

  /// Fill of primary action buttons.
  final Color accent;
  final Color onAccent;

  /// Links and text buttons (lighter than [accent] in dark mode so it reads).
  final Color accentText;
  final Color accentSoft;

  final Color paid;
  final Color due;
  final Color dueSoft;
  final Color waiting;
  final Color waitingSoft;

  final Color shadow;

  static const light = Clarity._(
    ground: Color(0xFFF5F5F2),
    surface: Color(0xFFFFFFFF),
    field: Color(0xFFF2F2EF),
    track: Color(0xFFEAEAE6),
    hairline: Color(0xFFECECE8),
    ink: Color(0xFF111114),
    onInk: Color(0xFFFFFFFF),
    secondary: Color(0xFF5E5E66),
    accent: Color(0xFF1E4FD8),
    onAccent: Color(0xFFFFFFFF),
    accentText: Color(0xFF1E4FD8),
    accentSoft: Color(0xFFEBF0FC),
    paid: Color(0xFF137A4B),
    due: Color(0xFFC4321F),
    dueSoft: Color(0xFFFCEAE7),
    waiting: Color(0xFF9A5800),
    waitingSoft: Color(0xFFFBF0DC),
    shadow: Color(0xFF111114),
  );

  static const dark = Clarity._(
    ground: Color(0xFF0B0B0D),
    surface: Color(0xFF1A1A1E),
    field: Color(0xFF242428),
    track: Color(0xFF2A2A2E),
    hairline: Color(0xFF2A2A2E),
    ink: Color(0xFFF4F4F5),
    onInk: Color(0xFF111114),
    secondary: Color(0xFFA1A1A8),
    accent: Color(0xFF3D6BF5),
    onAccent: Color(0xFFFFFFFF),
    accentText: Color(0xFF8AAAFF),
    accentSoft: Color(0xFF1B2540),
    paid: Color(0xFF3FCB86),
    due: Color(0xFFFF7A66),
    dueSoft: Color(0xFF3A1D1B),
    waiting: Color(0xFFE8A33D),
    waitingSoft: Color(0xFF33270F),
    shadow: Color(0xFF000000),
  );

  static Clarity of(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? dark : light;
}

/// Corner radii used across the redesign.
class CRadius {
  static const segment = 10.0;
  static const button = 16.0;
  static const card = 18.0;
  static const hero = 22.0;
  static const sheet = 28.0;
}

/// The OptiBook mark: two lens rings, drawn rather than an icon so it stays
/// crisp at every size.
class LensMark extends StatelessWidget {
  const LensMark({super.key, required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _LensPainter(color));
}

class _LensPainter extends CustomPainter {
  const _LensPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on a 32-unit grid: rings of radius 6 at (10, 17) and (22, 17).
    final u = size.width / 32;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * u
      ..isAntiAlias = true;
    canvas.drawCircle(Offset(10 * u, 17 * u), 6 * u, paint);
    canvas.drawCircle(Offset(22 * u, 17 * u), 6 * u, paint);
  }

  @override
  bool shouldRepaint(_LensPainter old) => old.color != color;
}

/// The brand's colours: the ink tile and the warm gold of the lens gleam.
abstract final class Brand {
  static const ink = Color(0xFF111114);
  static const gold = Color(0xFFE3B35C);
}

/// The OptiBook logo: soft-square spectacles with a gold gleam on the left lens
/// (design/logos/chosen/optibook-icon.svg). [width] is the width of the
/// spectacles themselves; they're drawn centred in a box of that width.
class OptiBookMark extends StatelessWidget {
  const OptiBookMark({super.key, required this.width, this.color = Colors.white, this.gleam = Brand.gold});
  final double width;
  final Color color;
  final Color gleam;

  /// The spectacles' height for a given width.
  static double heightFor(double width) => width * _box.height / _box.width;

  /// Where the spectacles sit on the logo's 1024 grid, strokes included.
  static const _box = Rect.fromLTRB(149, 381, 875, 687);

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'OptiBook',
    image: true,
    child: CustomPaint(size: Size(width, heightFor(width)), painter: _MarkPainter(color, gleam, _box)),
  );
}

/// Paints the spectacles from the logo's 1024 grid, scaled so [area] fills the canvas.
class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.color, this.gleam, this.area);
  final Color color;
  final Color gleam;
  final Rect area;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / area.width;
    canvas.save();
    canvas.scale(k);
    canvas.translate(-area.left, -area.top);
    Paint stroke(Color c, double w) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final frame = stroke(color, 54);
    for (final x in [176.0, 548.0]) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, 408, 300, 252), const Radius.circular(104)), frame);
    }
    canvas.drawPath(
      Path()
        ..moveTo(476, 470)
        ..quadraticBezierTo(512, 438, 548, 470),
      stroke(color, 42),
    );
    canvas.drawPath(
      Path()
        ..moveTo(244, 520)
        ..arcToPoint(const Offset(290, 462), radius: const Radius.circular(80)),
      stroke(gleam, 26),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color || old.gleam != gleam || old.area != area;
}

/// The app icon: the black tile with the spectacles, as on the Welcome screen.
/// The same in light and dark mode (with a faint rim on dark backgrounds).
class AppMarkTile extends StatelessWidget {
  const AppMarkTile({super.key, this.size = 96, this.shadow = true});
  final double size;

  /// A soft drop shadow, for the large tiles.
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Brand.ink,
        borderRadius: BorderRadius.circular(size * 232 / 1024),
        border: dark ? Border.all(color: Colors.white.withValues(alpha: 0.1)) : null,
        boxShadow: shadow && !dark
            ? [
                BoxShadow(
                  color: c.shadow.withValues(alpha: 0.22),
                  blurRadius: size * 0.42,
                  offset: Offset(0, size * 0.19),
                ),
              ]
            : null,
      ),
      alignment: Alignment.center,
      // On the icon the spectacles span 726 of its 1024 width.
      child: OptiBookMark(width: size * 726 / 1024),
    );
  }
}

/// Two or three options in a soft trough, the chosen one raised in white.
class ClaritySegmented<T> extends StatelessWidget {
  const ClaritySegmented({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onChanged,
  });
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: c.track, borderRadius: BorderRadius.circular(CRadius.segment + 2)),
      child: Row(
        children: [
          for (final v in values)
            Expanded(
              child: Semantics(
                button: true,
                selected: v == selected,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    if (v != selected) Motion.tick();
                    onChanged(v);
                  },
                  child: AnimatedContainer(
                    duration: Motion.medium,
                    curve: Motion.enter,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: v == selected ? (dark ? const Color(0xFF3A3A40) : c.surface) : Colors.transparent,
                      borderRadius: BorderRadius.circular(CRadius.segment),
                      boxShadow: v == selected && !dark
                          ? [
                              BoxShadow(
                                color: c.shadow.withValues(alpha: 0.12),
                                blurRadius: 3,
                                offset: const Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      label(v),
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        color: c.ink,
                        fontWeight: v == selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A soft filled text field: no outline until focused, then a sapphire ring.
InputDecoration clarityField(BuildContext context, {required String label, String? helper, Widget? suffix}) {
  final c = Clarity.of(context);
  OutlineInputBorder ring(Color color, double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: width == 0 ? BorderSide.none : BorderSide(color: color, width: width),
  );
  return InputDecoration(
    labelText: label,
    helperText: helper,
    helperMaxLines: 2,
    suffixIcon: suffix,
    filled: true,
    fillColor: c.field,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
    labelStyle: TextStyle(fontFamily: 'Inter', fontSize: 16, color: c.secondary),
    floatingLabelStyle: TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600, color: c.accentText),
    helperStyle: TextStyle(fontFamily: 'Inter', fontSize: 12.5, color: c.secondary, height: 1.35),
    errorStyle: TextStyle(fontFamily: 'Inter', fontSize: 12.5, color: c.due, height: 1.35),
    border: ring(c.field, 0),
    enabledBorder: ring(c.field, 0),
    focusedBorder: ring(c.accent, 2),
    errorBorder: ring(c.due, 1.2),
    focusedErrorBorder: ring(c.due, 2),
  );
}

/// Full-width 56dp button in one of the redesign's three weights.
enum ClarityButtonKind { ink, accent, plain }

class ClarityButton extends StatelessWidget {
  const ClarityButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.kind = ClarityButtonKind.accent,
    this.busy = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final ClarityButtonKind kind;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final (bg, fg, border) = switch (kind) {
      ClarityButtonKind.ink => (c.ink, c.onInk, null),
      ClarityButtonKind.accent => (c.accent, c.onAccent, null),
      ClarityButtonKind.plain => (c.surface, c.ink, BorderSide(color: c.ink.withValues(alpha: 0.08))),
    };
    // While busy the button keeps its colour and shows a spinner; when merely
    // disabled (another action is running) it dims.
    final enabled = onPressed != null;
    return AnimatedOpacity(
      duration: Motion.fast,
      opacity: enabled || busy ? 1 : 0.5,
      child: FilledButton(
        onPressed: busy ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          disabledBackgroundColor: bg,
          disabledForegroundColor: fg,
          minimumSize: const Size.fromHeight(56),
          elevation: 0,
          side: border,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CRadius.button)),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 17,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
        child: busy
            ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: fg))
            : Text(label),
      ),
    );
  }
}

/// The ☰ glyph: two full lines and a shorter third, drawn so it matches the
/// redesign's stroke weight.
class MenuGlyph extends StatelessWidget {
  const MenuGlyph({super.key, required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(22, 16), painter: _MenuPainter(color));
}

class _MenuPainter extends CustomPainter {
  const _MenuPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(1, 1), const Offset(21, 1), paint);
    canvas.drawLine(const Offset(1, 8), const Offset(21, 8), paint);
    canvas.drawLine(const Offset(1, 15), const Offset(14, 15), paint);
  }

  @override
  bool shouldRepaint(_MenuPainter old) => old.color != color;
}

/// Up to two initials: "Sunita Devi" → "SD", "ramesh" → "R".
String initialsOf(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '';
  final first = words.first.characters.first;
  final last = words.length > 1 ? words.last.characters.first : '';
  return (first + last).toUpperCase();
}

/// A round avatar with someone's initials. [ink] is the account's own avatar
/// (ink fill); otherwise a soft tint picked from the name, so the same customer
/// always gets the same colour.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({super.key, required this.name, this.size = 40, this.ink = false});
  final String name;
  final double size;
  final bool ink;

  static const _light = [
    (Color(0xFFE4F3EA), Color(0xFF0F5E3A)),
    (Color(0xFFE9E3D8), Color(0xFF5B4A2E)),
    (Color(0xFFE6ECFB), Color(0xFF1B3E9E)),
    (Color(0xFFF6E4E0), Color(0xFF8A2E1F)),
    (Color(0xFFEDE6F4), Color(0xFF55307A)),
  ];
  static const _dark = [
    (Color(0xFF173528), Color(0xFF8FDDB4)),
    (Color(0xFF332C20), Color(0xFFDCC9A6)),
    (Color(0xFF1B2540), Color(0xFFA9BFFF)),
    (Color(0xFF3A1F1B), Color(0xFFF2AFA3)),
    (Color(0xFF2B2136), Color(0xFFCDB3EA)),
  ];

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final text = initialsOf(name);
    final Color bg, fg;
    if (ink) {
      (bg, fg) = (c.ink, c.onInk);
    } else {
      final palette = Theme.of(context).brightness == Brightness.dark ? _dark : _light;
      final hash = name.codeUnits.fold(0, (h, u) => (h * 31 + u) & 0x7fffffff);
      (bg, fg) = palette[hash % palette.length];
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: text.isEmpty
          ? Icon(Icons.person_outline_rounded, color: fg, size: size * 0.5)
          : Text(
              text,
              style: TextStyle(fontFamily: 'Inter', fontSize: size * 0.37, fontWeight: FontWeight.w600, color: fg),
            ),
    );
  }
}

/// Small caps heading above a group, e.g. NEEDS ATTENTION.
class ClaritySectionLabel extends StatelessWidget {
  const ClaritySectionLabel(this.text, {super.key, this.trailing, this.top = 26, this.color});
  final String text;
  final Widget? trailing;

  /// Defaults to the secondary grey; amber for "Ready for pick-up".
  final Color? color;

  /// Space above the label: less between letter groups in a long list.
  final double top;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(4, top, 0, 10),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                text.toUpperCase(),
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                  color: color ?? c.secondary,
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A white rounded card for grouped rows, with hairlines between them. Rows
/// ripple inside its corners.
class ClarityGroup extends StatelessWidget {
  const ClarityGroup({super.key, required this.children, this.indent = 16});
  final List<Widget> children;

  /// Where the hairlines start, so they line up with the rows' text.
  final double indent;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.circular(CRadius.card),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, indent: indent, color: c.hairline),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// One row of a [ClarityGroup], drawn on its own: the card's top corners on the
/// [first] row, its bottom corners on the [last], a hairline above every other row.
/// Long lists use it so each row is built only when it scrolls into view
/// (a [ClarityGroup] builds all its rows at once). Looks identical.
class ClarityGroupSlice extends StatelessWidget {
  const ClarityGroupSlice({super.key, required this.child, required this.first, required this.last, this.indent = 16});
  final Widget child;
  final bool first;
  final bool last;
  final double indent;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    const r = Radius.circular(CRadius.card);
    return Material(
      color: c.surface,
      borderRadius: BorderRadius.vertical(top: first ? r : Radius.zero, bottom: last ? r : Radius.zero),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!first) Divider(height: 1, thickness: 1, indent: indent, color: c.hairline),
          child,
        ],
      ),
    );
  }
}

/// Tabular figures, for money and counts.
const clarityTabular = [FontFeature.tabularFigures()];

/// Inter at a size and weight, in a colour.
TextStyle inter(double size, Color color, {FontWeight weight = FontWeight.w400, double? spacing, double? height}) =>
    TextStyle(
      fontFamily: 'Inter',
      fontSize: size,
      fontWeight: weight,
      color: color,
      letterSpacing: spacing,
      height: height,
    );

/// A soft search box: a rounded trough with a magnifier, no outline.
class ClaritySearchField extends StatelessWidget {
  const ClaritySearchField({super.key, required this.hint, required this.onChanged, this.label});
  final String hint;
  final ValueChanged<String> onChanged;

  /// What a screen reader calls the field, e.g. "Search customers".
  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    const none = OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14)), borderSide: BorderSide.none);
    return Semantics(
      label: label,
      textField: true,
      child: TextField(
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        cursorColor: c.accent,
        style: inter(16, c.ink),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: inter(16, c.secondary),
          prefixIcon: Icon(Icons.search_rounded, size: 21, color: c.secondary),
          prefixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          filled: true,
          fillColor: c.track,
          border: none,
          enabledBorder: none,
          focusedBorder: none,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
        ),
      ),
    );
  }
}
