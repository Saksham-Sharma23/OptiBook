import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'clarity.dart';

/// Semantic colour tokens. Screens use these, never raw hex values.
@immutable
class AppTokens extends ThemeExtension<AppTokens> {
  const AppTokens({
    required this.bg,
    required this.surface,
    required this.surfaceMuted,
    required this.border,
    required this.text,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.success,
    required this.successSoft,
    required this.danger,
    required this.dangerSoft,
    required this.warning,
    required this.warningSoft,
    required this.info,
    required this.infoSoft,
  });

  final Color bg;
  final Color surface;
  final Color surfaceMuted;
  final Color border;
  final Color text;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color onAccent;
  final Color accentSoft;
  final Color success;
  final Color successSoft;
  final Color danger;
  final Color dangerSoft;
  final Color warning;
  final Color warningSoft;
  final Color info;
  final Color infoSoft;

  static const light = AppTokens(
    bg: Color(0xFFF6F5F2),
    surface: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFF0EEEA),
    border: Color(0xFFE5E2DC),
    text: Color(0xFF17181B),
    textSecondary: Color(0xFF5E6166),
    textTertiary: Color(0xFF8C8F95),
    accent: Color(0xFF1E3A5F),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFE6ECF3),
    success: Color(0xFF0F7A5A),
    successSoft: Color(0xFFE3F2EC),
    danger: Color(0xFFB42318),
    dangerSoft: Color(0xFFFBEAE8),
    warning: Color(0xFFA15C07),
    warningSoft: Color(0xFFFBF0DD),
    info: Color(0xFF2F5DA8),
    infoSoft: Color(0xFFE7EEF9),
  );

  static const dark = AppTokens(
    bg: Color(0xFF0F1114),
    surface: Color(0xFF17191D),
    surfaceMuted: Color(0xFF202328),
    border: Color(0xFF2A2D33),
    text: Color(0xFFECEDEF),
    textSecondary: Color(0xFFA3A7AE),
    textTertiary: Color(0xFF7A7E86),
    accent: Color(0xFF9DB9DF),
    onAccent: Color(0xFF0F1114),
    accentSoft: Color(0xFF1E2A3A),
    success: Color(0xFF5CC9A0),
    successSoft: Color(0xFF15302A),
    danger: Color(0xFFF08A80),
    dangerSoft: Color(0xFF3A1D1B),
    warning: Color(0xFFE8B567),
    warningSoft: Color(0xFF35290F),
    info: Color(0xFF8FB0E8),
    infoSoft: Color(0xFF1C2638),
  );

  @override
  AppTokens copyWith() => this;

  @override
  AppTokens lerp(ThemeExtension<AppTokens>? other, double t) {
    if (other is! AppTokens) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppTokens(
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      surfaceMuted: l(surfaceMuted, other.surfaceMuted),
      border: l(border, other.border),
      text: l(text, other.text),
      textSecondary: l(textSecondary, other.textSecondary),
      textTertiary: l(textTertiary, other.textTertiary),
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      accentSoft: l(accentSoft, other.accentSoft),
      success: l(success, other.success),
      successSoft: l(successSoft, other.successSoft),
      danger: l(danger, other.danger),
      dangerSoft: l(dangerSoft, other.dangerSoft),
      warning: l(warning, other.warning),
      warningSoft: l(warningSoft, other.warningSoft),
      info: l(info, other.info),
      infoSoft: l(infoSoft, other.infoSoft),
    );
  }
}

extension ThemeX on BuildContext {
  AppTokens get tokens => Theme.of(this).extension<AppTokens>()!;
  TextTheme get text => Theme.of(this).textTheme;
}

/// Spacing scale (8dp rhythm) and radii.
class Space {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
  static const page = 20.0; // horizontal page gutter
}

class Radii {
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
}

/// Tabular figures so amounts and lens powers line up in columns.
const tabular = [FontFeature.tabularFigures()];

ThemeData buildTheme(Brightness brightness) {
  final t = brightness == Brightness.light ? AppTokens.light : AppTokens.dark;
  // The redesign's colours, for the parts every screen shares (bars, dialogs, sheets).
  final c = brightness == Brightness.light ? Clarity.light : Clarity.dark;
  TextStyle inter(double size, Color color, [FontWeight weight = FontWeight.w400, double? height]) =>
      TextStyle(fontFamily: 'Inter', fontSize: size, fontWeight: weight, color: color, height: height);
  final scheme = ColorScheme(
    brightness: brightness,
    primary: c.accent,
    onPrimary: c.onAccent,
    primaryContainer: c.accentSoft,
    onPrimaryContainer: c.accentText,
    secondary: c.accent,
    onSecondary: c.onAccent,
    secondaryContainer: c.accentSoft,
    onSecondaryContainer: c.accentText,
    error: t.danger,
    onError: t.surface,
    surface: t.surface,
    onSurface: t.text,
    onSurfaceVariant: t.textSecondary,
    surfaceContainerLowest: t.surface,
    surfaceContainerLow: t.surface,
    surfaceContainer: t.surface,
    surfaceContainerHigh: t.surface,
    surfaceContainerHighest: t.surfaceMuted,
    outline: t.border,
    outlineVariant: t.border,
  );

  TextStyle s(double size, FontWeight w, Color c, {double height = 1.35, double ls = 0}) =>
      TextStyle(fontFamily: 'Inter', fontSize: size, fontWeight: w, color: c, height: height, letterSpacing: ls);

  final textTheme = TextTheme(
    displaySmall: s(34, FontWeight.w700, t.text, height: 1.15, ls: -0.8),
    headlineMedium: s(28, FontWeight.w700, t.text, height: 1.2, ls: -0.6),
    headlineSmall: s(22, FontWeight.w600, t.text, height: 1.25, ls: -0.3),
    titleLarge: s(18, FontWeight.w600, t.text, ls: -0.2),
    titleMedium: s(16, FontWeight.w600, t.text, ls: -0.1),
    titleSmall: s(14, FontWeight.w600, t.text),
    bodyLarge: s(16, FontWeight.w400, t.text, height: 1.5),
    bodyMedium: s(14, FontWeight.w400, t.textSecondary, height: 1.45),
    bodySmall: s(12.5, FontWeight.w400, t.textSecondary, height: 1.4),
    labelLarge: s(15, FontWeight.w600, t.text),
    labelMedium: s(13, FontWeight.w500, t.textSecondary),
    labelSmall: s(11.5, FontWeight.w600, t.textTertiary, ls: 0.6),
  );

  final inputBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(Radii.md),
    borderSide: BorderSide(color: t.border),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: 'Inter',
    colorScheme: scheme,
    textTheme: textTheme,
    scaffoldBackgroundColor: t.bg,
    canvasColor: t.bg,
    extensions: [t],
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
    dividerTheme: DividerThemeData(color: t.border, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: t.textSecondary, size: 22),
    appBarTheme: AppBarTheme(
      backgroundColor: t.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: t.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      systemOverlayStyle: brightness == Brightness.light ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
    ),
    cardTheme: CardThemeData(
      color: t.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.lg),
        side: BorderSide(color: t.border),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(borderSide: BorderSide(color: t.accent, width: 1.6)),
      errorBorder: inputBorder.copyWith(borderSide: BorderSide(color: t.danger)),
      focusedErrorBorder: inputBorder.copyWith(borderSide: BorderSide(color: t.danger, width: 1.6)),
      labelStyle: textTheme.bodyMedium,
      floatingLabelStyle: textTheme.labelMedium?.copyWith(color: t.accent),
      hintStyle: textTheme.bodyMedium?.copyWith(color: t.textTertiary),
      helperStyle: textTheme.bodySmall,
      prefixIconColor: t.textTertiary,
      suffixIconColor: t.textTertiary,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: t.accent,
        foregroundColor: t.onAccent,
        disabledBackgroundColor: t.surfaceMuted,
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        textStyle: textTheme.labelLarge,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.text,
        minimumSize: const Size(64, 48),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        side: BorderSide(color: t.border),
        backgroundColor: t.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md)),
        textStyle: textTheme.labelLarge?.copyWith(fontSize: 14.5),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.accentText,
        minimumSize: const Size(48, 44),
        textStyle: textTheme.labelLarge?.copyWith(fontSize: 14.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: t.text, minimumSize: const Size(48, 48)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: t.accent,
      foregroundColor: t.onAccent,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      extendedTextStyle: textTheme.labelLarge?.copyWith(color: t.onAccent),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: t.surface,
      selectedColor: t.accent,
      secondarySelectedColor: t.accent,
      side: BorderSide(color: t.border),
      labelStyle: textTheme.labelMedium?.copyWith(color: t.text),
      secondaryLabelStyle: textTheme.labelMedium?.copyWith(color: t.onAccent),
      checkmarkColor: t.onAccent,
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      shape: const StadiumBorder(),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        visualDensity: VisualDensity.standard,
        minimumSize: const WidgetStatePropertyAll(Size(48, 44)),
        side: WidgetStatePropertyAll(BorderSide(color: t.border)),
        textStyle: WidgetStatePropertyAll(textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? t.accentSoft : t.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? t.accent : t.textSecondary,
        ),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md))),
      ),
      selectedIcon: const Icon(Icons.check, size: 16),
    ),
    navigationBarTheme: NavigationBarThemeData(
      // The pill around the bar is drawn by the shell (router.dart), so the bar itself is clear.
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 64,
      // No pill behind the chosen tab: its filled icon and blue label say it.
      indicatorColor: Colors.transparent,
      indicatorShape: const StadiumBorder(),
      overlayColor: WidgetStatePropertyAll(c.accent.withValues(alpha: 0.06)),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(size: 24, color: s.contains(WidgetState.selected) ? c.accentText : c.secondary),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? inter(11.5, c.accentText, FontWeight.w600)
            : inter(11.5, c.secondary, FontWeight.w500),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: c.surface,
      showDragHandle: true,
      dragHandleColor: c.track,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(CRadius.sheet))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: inter(19, c.ink, FontWeight.w700),
      contentTextStyle: inter(15, c.secondary, FontWeight.w400, 1.45),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: brightness == Brightness.light ? const Color(0xFF1F2226) : const Color(0xFFECEDEF),
      contentTextStyle: inter(
        15,
        brightness == Brightness.light ? Colors.white : const Color(0xFF17181B),
        FontWeight.w500,
      ),
      actionTextColor: brightness == Brightness.light ? const Color(0xFF8AAAFF) : c.accent,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      elevation: 0,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shadowColor: c.shadow.withValues(alpha: 0.3),
      textStyle: inter(16, c.ink),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(CRadius.card)),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      side: BorderSide(color: t.textTertiary, width: 1.5),
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.accent : Colors.transparent,
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: t.textSecondary,
      titleTextStyle: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
      subtitleTextStyle: textTheme.bodyMedium,
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.lg),
      minVerticalPadding: 12,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent, linearTrackColor: c.track),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      headerBackgroundColor: c.surface,
      headerForegroundColor: c.ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      rangePickerBackgroundColor: c.surface,
      rangePickerSurfaceTintColor: Colors.transparent,
      rangeSelectionBackgroundColor: c.accentSoft,
    ),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: c.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: FadeForwardsPageTransitionsBuilder()},
    ),
  );
}
