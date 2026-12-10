import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clarity.dart';

/// A page opened above the tabs (Settings, Profile, About…): "‹ Back" at the
/// top left, the page's own buttons at the right, an optional big title, then
/// its content. A [bottom] stays pinned above the keyboard.
class ClarityPage extends StatelessWidget {
  const ClarityPage({
    super.key,
    this.title,
    this.leading,
    this.actions = const [],
    required this.children,
    this.bottom,
    this.padding = const EdgeInsets.fromLTRB(20, 4, 20, 32),
  });

  /// The big title under the top bar. Leave out for pages that centre their own.
  final String? title;

  /// In place of "‹ Back", e.g. "Cancel" on a form.
  final Widget? leading;
  final List<Widget> actions;
  final List<Widget> children;
  final Widget? bottom;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final canPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: c.ground,
        // In the Scaffold's bottom bar, not the body, so messages (snackbars)
        // float above the buttons instead of covering them.
        bottomNavigationBar: bottom == null
            ? null
            : SafeArea(
                top: false,
                child: Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 16), child: bottom),
              ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 12, 0),
                child: SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      leading ?? (canPop ? const ClarityBackButton() : const SizedBox.shrink()),
                      const Spacer(),
                      ...actions,
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: padding,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    if (title != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 2, bottom: 6),
                        child: Semantics(
                          header: true,
                          child: Text(
                            title!,
                            style: inter(32, c.ink, weight: FontWeight.w700, spacing: -1, height: 1.15),
                          ),
                        ),
                      ),
                    ...children,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "‹ Back". Goes through the page's own checks (e.g. unsaved changes).
class ClarityBackButton extends StatelessWidget {
  const ClarityBackButton({super.key, this.label = 'Back'});
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Tooltip(
      message: 'Back',
      child: TextButton.icon(
        onPressed: () => Navigator.maybePop(context),
        style: TextButton.styleFrom(
          foregroundColor: c.accentText,
          padding: const EdgeInsets.fromLTRB(4, 0, 12, 0),
          minimumSize: const Size(0, 44),
          textStyle: inter(16, c.accentText, weight: FontWeight.w500),
        ),
        icon: const Icon(Icons.chevron_left_rounded, size: 28),
        label: Text(label),
      ),
    );
  }
}

/// A text button in the top bar: Save, Empty, Sign out…
class TopBarButton extends StatelessWidget {
  const TopBarButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.color,
    this.bold = false,
    this.busy = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final Color? color;
  final bool bold;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final fg = color ?? c.accentText;
    return TextButton(
      onPressed: busy ? null : onPressed,
      style: TextButton.styleFrom(
        foregroundColor: fg,
        disabledForegroundColor: fg.withValues(alpha: 0.4),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(0, 44),
        textStyle: inter(16, fg, weight: bold ? FontWeight.w600 : FontWeight.w500),
      ),
      child: busy
          ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
          : Text(label),
    );
  }
}

/// One row in a white group: an optional leading tile, a title (and a line
/// under it), and on the right a value, a switch or a chevron.
class ClarityRow extends StatelessWidget {
  const ClarityRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.value,
    this.trailing,
    this.chevron = false,
    this.onTap,
    this.titleColor,
    this.titleWeight = FontWeight.w400,
  });
  final String title;
  final String? subtitle;
  final Widget? leading;

  /// Grey text at the right, e.g. "Google".
  final String? value;
  final Widget? trailing;
  final bool chevron;
  final VoidCallback? onTap;
  final Color? titleColor;
  final FontWeight titleWeight;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 14)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: inter(16, titleColor ?? c.ink, weight: titleWeight)),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: inter(13.5, c.secondary, height: 1.35)),
                ],
              ],
            ),
          ),
          if (value != null) ...[
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                value!,
                style: inter(15, c.secondary).copyWith(fontFeatures: clarityTabular),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
              ),
            ),
          ],
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          if (chevron) ...[
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, size: 22, color: c.secondary.withValues(alpha: 0.6)),
          ],
        ],
      ),
    );
    return onTap == null ? row : InkWell(onTap: onTap, child: row);
  }
}

/// A row with an on/off switch (green when on). The whole row toggles it.
class ClaritySwitchRow extends StatelessWidget {
  const ClaritySwitchRow({super.key, required this.title, this.subtitle, required this.value, required this.onChanged});
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return MergeSemantics(
      child: ClarityRow(
        title: title,
        subtitle: subtitle,
        onTap: () => onChanged(!value),
        trailing: Switch(
          value: value,
          onChanged: onChanged,
          activeTrackColor: c.paid,
          activeThumbColor: Colors.white,
          inactiveTrackColor: c.track,
          inactiveThumbColor: Colors.white,
          trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    );
  }
}

/// A coloured rounded square with a white icon, leading a row.
class IconTile extends StatelessWidget {
  const IconTile({super.key, required this.icon, required this.color, this.size = 40});
  final Widget icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size * 0.28)),
    child: icon,
  );
}

/// A form field inside a white group: a small label above the value, no box.
/// The label turns blue while the field is focused.
class ClarityFormField extends StatefulWidget {
  const ClarityFormField({
    super.key,
    required this.label,
    this.controller,
    this.hint,
    this.validator,
    this.keyboardType,
    this.inputFormatters,
    this.textCapitalization = TextCapitalization.none,
    this.textInputAction,
    this.maxLines = 1,
    this.enabled = true,
    this.obscureText = false,
    this.autofocus = false,
    this.prefixText,
    this.suffix,
    this.onChanged,
    this.helper,
    this.tabular = false,
  });
  final String label;
  final TextEditingController? controller;
  final String? hint;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextCapitalization textCapitalization;
  final TextInputAction? textInputAction;
  final int? maxLines;
  final bool enabled;
  final bool obscureText;
  final bool autofocus;
  final String? prefixText;
  final Widget? suffix;
  final ValueChanged<String>? onChanged;
  final String? helper;
  final bool tabular;

  @override
  State<ClarityFormField> createState() => _ClarityFormFieldState();
}

class _ClarityFormFieldState extends State<ClarityFormField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final style = inter(17, c.ink);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 11, widget.suffix == null ? 16 : 4, 9),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.label,
                  style: inter(12.5, _focus.hasFocus ? c.accentText : c.secondary, weight: FontWeight.w600),
                ),
                TextFormField(
                  controller: widget.controller,
                  focusNode: _focus,
                  validator: widget.validator,
                  keyboardType: widget.keyboardType,
                  inputFormatters: widget.inputFormatters,
                  textCapitalization: widget.textCapitalization,
                  textInputAction: widget.textInputAction,
                  maxLines: widget.obscureText ? 1 : widget.maxLines,
                  minLines: 1,
                  enabled: widget.enabled,
                  obscureText: widget.obscureText,
                  autofocus: widget.autofocus,
                  onChanged: widget.onChanged,
                  cursorColor: c.accent,
                  style: widget.tabular ? style.copyWith(fontFeatures: clarityTabular) : style,
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    filled: false,
                    contentPadding: const EdgeInsets.only(top: 3, bottom: 2),
                    hintText: widget.hint,
                    hintStyle: inter(17, c.secondary.withValues(alpha: 0.7)),
                    prefixText: widget.prefixText,
                    prefixStyle: inter(17, c.secondary),
                    helperText: widget.helper,
                    helperStyle: inter(12.5, c.secondary),
                    errorStyle: inter(12.5, c.due, weight: FontWeight.w500),
                    errorMaxLines: 2,
                  ),
                ),
              ],
            ),
          ),
          ?widget.suffix,
        ],
      ),
    );
  }
}

/// Small grey text under a group: an explanation, or a footnote.
class ClarityFootnote extends StatelessWidget {
  const ClarityFootnote(this.text, {super.key, this.icon, this.center = false});
  final String text;
  final IconData? icon;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final words = Text(
      text,
      textAlign: center ? TextAlign.center : TextAlign.start,
      style: inter(13.5, c.secondary, height: 1.45),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
      child: icon == null
          ? words
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(icon, size: 18, color: c.secondary),
                ),
                const SizedBox(width: 10),
                Expanded(child: words),
              ],
            ),
    );
  }
}

/// A tinted card for something that needs reading: a warning (amber) or an
/// error (red).
class ClarityNotice extends StatelessWidget {
  const ClarityNotice({super.key, required this.text, this.danger = false, this.icon});
  final String text;
  final bool danger;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = danger ? c.due : (dark ? c.waiting : const Color(0xFF6E3F00));
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
      decoration: BoxDecoration(color: danger ? c.dueSoft : c.waitingSoft, borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon ?? (danger ? Icons.error_outline_rounded : Icons.info_outline_rounded), size: 20, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: inter(14, fg, weight: FontWeight.w500, height: 1.4)),
          ),
        ],
      ),
    );
  }
}

/// A bottom sheet in the redesign's look: white, 28 corners, a grab handle,
/// lifted above the keyboard.
Future<T?> showClaritySheet<T>(BuildContext context, WidgetBuilder builder) {
  final c = Clarity.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: c.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(CRadius.sheet))),
    builder: builder,
  );
}

/// The title of a sheet, with an optional line under it.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.title, {super.key, this.subtitle});
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: inter(22, c.ink, weight: FontWeight.w700, spacing: -0.4)),
        if (subtitle != null) ...[
          const SizedBox(height: 3),
          Text(subtitle!, style: inter(15, c.secondary, height: 1.4).copyWith(fontFeatures: clarityTabular)),
        ],
      ],
    );
  }
}

/// "Subtotal ............ ₹6,500": a label and an amount on one line.
class ClarityKeyValue extends StatelessWidget {
  const ClarityKeyValue(this.label, this.value, {super.key, this.strong = false, this.color, this.trailing});
  final String label;
  final String value;
  final bool strong;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final size = strong ? 17.0 : 15.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: inter(size, strong ? c.ink : c.secondary, weight: strong ? FontWeight.w600 : FontWeight.w400),
            ),
          ),
          Text(
            value,
            style: inter(
              size,
              color ?? c.ink,
              weight: strong || color != null ? FontWeight.w600 : FontWeight.w400,
            ).copyWith(fontFeatures: clarityTabular),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A short pill of choices that wraps onto more lines, e.g. an order's status.
class ClarityChips<T> extends StatelessWidget {
  const ClarityChips({
    super.key,
    required this.values,
    required this.selected,
    required this.label,
    required this.onSelected,
  });
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final v in values)
          Semantics(
            button: true,
            selected: v == selected,
            child: Material(
              color: v == selected ? c.ink : c.surface,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onSelected(v),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  child: Text(
                    label(v),
                    style: inter(
                      14,
                      v == selected ? c.onInk : c.ink,
                      weight: v == selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Gives every plain text field below it the redesign's look: white, rounded,
/// no outline until focused, then a blue ring. For forms whose fields come
/// from shared widgets (date of birth and age, for example).
class ClarityInputs extends StatelessWidget {
  const ClarityInputs({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final base = Theme.of(context);
    OutlineInputBorder ring(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: width == 0 ? BorderSide.none : BorderSide(color: color, width: width),
    );
    return Theme(
      data: base.copyWith(
        textSelectionTheme: base.textSelectionTheme.copyWith(cursorColor: c.accent),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: c.surface,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
          border: ring(c.surface, 0),
          enabledBorder: ring(c.surface, 0),
          disabledBorder: ring(c.surface, 0),
          focusedBorder: ring(c.accent, 2),
          errorBorder: ring(c.due, 1.2),
          focusedErrorBorder: ring(c.due, 2),
          labelStyle: inter(16, c.secondary),
          floatingLabelStyle: inter(14, c.accentText, weight: FontWeight.w600),
          hintStyle: inter(16, c.secondary.withValues(alpha: 0.7)),
          helperStyle: inter(12.5, c.secondary, height: 1.35),
          errorStyle: inter(12.5, c.due, height: 1.35),
          prefixStyle: inter(16, c.secondary),
          suffixStyle: inter(16, c.secondary),
          prefixIconColor: c.secondary,
          suffixIconColor: c.secondary,
        ),
      ),
      child: child,
    );
  }
}

/// Text fields that sit inside a white card as its rows: no fill and no box,
/// just the label and the value, with hairlines between rows (see [ClarityGroup]).
class CardInputs extends StatelessWidget {
  const CardInputs({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final base = Theme.of(context);
    const none = InputBorder.none;
    return Theme(
      data: base.copyWith(
        textSelectionTheme: base.textSelectionTheme.copyWith(cursorColor: c.accent),
        inputDecorationTheme: InputDecorationTheme(
          filled: false,
          isDense: true,
          contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          border: none,
          enabledBorder: none,
          disabledBorder: none,
          focusedBorder: none,
          errorBorder: none,
          focusedErrorBorder: none,
          labelStyle: inter(16, c.secondary),
          floatingLabelStyle: inter(13.5, c.accentText, weight: FontWeight.w600),
          hintStyle: inter(16, c.secondary.withValues(alpha: 0.7)),
          helperStyle: inter(12.5, c.secondary, height: 1.35),
          errorStyle: inter(12.5, c.due, height: 1.35),
          prefixStyle: inter(16, c.secondary),
          suffixStyle: inter(16, c.secondary),
          prefixIconColor: c.secondary,
          suffixIconColor: c.secondary,
        ),
      ),
      child: child,
    );
  }
}

/// A small filled box for a short number inside a card row (discount, IPD).
InputDecoration miniField(BuildContext context, {String? hint, String? prefix, String? suffix}) {
  final c = Clarity.of(context);
  const radius = BorderRadius.all(Radius.circular(10));
  return InputDecoration(
    isDense: true,
    filled: true,
    fillColor: c.field,
    hintText: hint,
    hintStyle: inter(15, c.secondary.withValues(alpha: 0.7)),
    prefixText: prefix,
    prefixStyle: inter(15, c.secondary),
    suffixText: suffix,
    suffixStyle: inter(15, c.secondary),
    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    border: const OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
    enabledBorder: const OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
    focusedBorder: OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: c.accent, width: 1.6),
    ),
  );
}
