import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/motion.dart';
import '../core/theme.dart';
import '../data/models/bill.dart';

// ---------------------------------------------------------------------------
// Page structure
// ---------------------------------------------------------------------------

/// Standard page: collapsing large title, scrolling body, optional FAB / bottom bar.
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    required this.slivers,
    this.fab,
    this.bottomBar,
    this.large = true,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final List<Widget> slivers;
  final Widget? fab;
  final Widget? bottomBar;

  /// Large title for top-level tabs, medium for detail and form pages.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final titleWidget = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
    final bar = large
        ? SliverAppBar.large(
            title: titleWidget,
            actions: [...actions, const SizedBox(width: Space.sm)],
            backgroundColor: t.bg,
            surfaceTintColor: Colors.transparent,
          )
        : SliverAppBar.medium(
            title: titleWidget,
            actions: [...actions, const SizedBox(width: Space.xs)],
            backgroundColor: t.bg,
            surfaceTintColor: Colors.transparent,
          );
    return Scaffold(
      floatingActionButton: fab,
      bottomNavigationBar: bottomBar,
      body: CustomScrollView(
        slivers: [
          bar,
          if (subtitle != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
                child: Text(subtitle!, style: context.text.bodyMedium),
              ),
            ),
          ...slivers,
          const SliverToBoxAdapter(child: SizedBox(height: 96)),
        ],
      ),
    );
  }
}

/// Horizontal page padding for a sliver.
class PagePad extends StatelessWidget {
  const PagePad({super.key, required this.child, this.top = 0, this.bottom = 0});
  final Widget child;
  final double top;
  final double bottom;

  @override
  Widget build(BuildContext context) => SliverPadding(
        padding: EdgeInsets.fromLTRB(Space.page, top, Space.page, bottom),
        sliver: SliverToBoxAdapter(child: child),
      );
}

/// Sticky bottom area for a page's main action.
class BottomActionBar extends StatelessWidget {
  const BottomActionBar({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(color: t.surface, border: Border(top: BorderSide(color: t.border))),
      child: SafeArea(
        top: false,
        child: Padding(padding: const EdgeInsets.fromLTRB(Space.page, Space.md, Space.page, Space.md), child: child),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Grouped lists
// ---------------------------------------------------------------------------

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing, this.top = Space.xl});
  final String text;
  final Widget? trailing;
  final double top;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.xs, top, 0, Space.sm),
      child: Row(
        children: [
          Expanded(child: Text(text.toUpperCase(), style: context.text.labelSmall)),
          ?trailing,
        ],
      ),
    );
  }
}

/// A rounded surface holding rows separated by hairlines.
class Group extends StatelessWidget {
  const Group({super.key, required this.children, this.padding});
  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) items.add(Divider(height: 1, indent: Space.lg, color: t.border));
      items.add(children[i]);
    }
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      padding: padding,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: items),
    );
  }
}

/// A plain surface panel with padding.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(Space.lg), this.color});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? t.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: color == null ? t.border : Colors.transparent),
      ),
      child: child,
    );
  }
}

class GroupRow extends StatelessWidget {
  const GroupRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.chevron = false,
    this.dense = false,
  });
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool chevron;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: Space.lg, vertical: dense ? 11 : 14),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: Space.md)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w500, height: 1.3)),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium?.copyWith(height: 1.3)),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: Space.sm), trailing!],
            if (chevron) ...[
              const SizedBox(width: Space.xs),
              Icon(Icons.chevron_right_rounded, color: t.textTertiary, size: 22),
            ],
          ],
        ),
      ),
    );
  }
}

/// Label on the left, value on the right. Used in summaries.
class KeyValue extends StatelessWidget {
  const KeyValue(this.label, this.value, {super.key, this.strong = false, this.color, this.padding = 5});
  final String label;
  final String value;
  final bool strong;
  final Color? color;
  final double padding;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final base = strong ? context.text.titleMedium : context.text.bodyMedium;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: padding),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: base?.copyWith(color: strong ? t.text : t.textSecondary))),
          const SizedBox(width: Space.md),
          Text(value, style: base?.copyWith(color: color ?? t.text, fontFeatures: tabular, fontWeight: strong ? FontWeight.w700 : FontWeight.w500)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Small pieces
// ---------------------------------------------------------------------------

class Avatar extends StatelessWidget {
  const Avatar(this.initials, {super.key, this.size = 40});
  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: t.accentSoft, shape: BoxShape.circle),
      child: Text(
        initials.isEmpty ? '?' : initials,
        style: TextStyle(color: t.accent, fontWeight: FontWeight.w600, fontSize: size * 0.36, letterSpacing: 0.2),
      ),
    );
  }
}

String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  return parts.take(2).map((p) => p[0].toUpperCase()).join();
}

({Color fg, Color bg}) statusColors(BuildContext context, OrderStatus s) {
  final t = context.tokens;
  return switch (s) {
    OrderStatus.ordered => (fg: t.warning, bg: t.warningSoft),
    OrderStatus.inLab => (fg: t.info, bg: t.infoSoft),
    OrderStatus.ready => (fg: t.success, bg: t.successSoft),
    OrderStatus.delivered => (fg: t.textTertiary, bg: t.surfaceMuted),
  };
}

/// Coloured dot + text, so status never relies on colour alone.
class StatusLabel extends StatelessWidget {
  const StatusLabel(this.status, {super.key});
  final OrderStatus status;

  @override
  Widget build(BuildContext context) {
    final c = statusColors(context, status);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(color: c.fg, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(status.label, style: context.text.labelMedium?.copyWith(color: c.fg, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, required this.fg, required this.bg});
  final String label;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
        child: Text(label, style: context.text.labelMedium?.copyWith(color: fg, fontWeight: FontWeight.w600, fontSize: 12)),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action});
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.xxl, vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: t.surfaceMuted, shape: BoxShape.circle),
            child: Icon(icon, color: t.textTertiary, size: 26),
          ),
          const SizedBox(height: Space.lg),
          Text(title, textAlign: TextAlign.center, style: context.text.titleMedium),
          if (message != null) ...[
            const SizedBox(height: Space.xs),
            Text(message!, textAlign: TextAlign.center, style: context.text.bodyMedium),
          ],
          if (action != null) ...[const SizedBox(height: Space.lg), action!],
        ],
      ),
    );
  }
}

/// Renders loading / error / data for an [AsyncValue] inside a sliver list.
class AsyncSliver<T> extends StatelessWidget {
  const AsyncSliver({super.key, required this.value, required this.builder});
  final AsyncValue<T> value;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) {
    return value.when(
      data: builder,
      loading: () => const SliverToBoxAdapter(
        child: Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
      ),
      error: (e, _) => SliverToBoxAdapter(
        child: EmptyState(icon: Icons.error_outline, title: 'Could not load', message: '$e'),
      ),
    );
  }
}

/// Keeps showing the last loaded list while the next page or a new search loads,
/// so "Show more" and typing don't flash a spinner over the whole list.
class StickyValue<T> {
  T? _last;

  AsyncValue<T> keep(AsyncValue<T> v) {
    if (v.hasValue) {
      _last = v.value;
      return v;
    }
    final last = _last;
    return v.isLoading && last != null ? AsyncValue.data(last) : v;
  }

  void reset() => _last = null;
}

/// Runs an action once typing pauses (searches query the server, so not on every key).
class Debouncer {
  Debouncer([this.delay = const Duration(milliseconds: 300)]);
  final Duration delay;
  Timer? _timer;

  void call(VoidCallback action) {
    _timer?.cancel();
    _timer = Timer(delay, action);
  }

  void dispose() => _timer?.cancel();
}

/// "Show more" at the end of a paged list.
class ShowMoreButton extends StatelessWidget {
  const ShowMoreButton({super.key, required this.onPressed, this.label = 'Show more'});
  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: Space.md),
        child: Center(
          child: TextButton.icon(
            onPressed: onPressed,
            icon: const Icon(Icons.expand_more_rounded, size: 20),
            label: Text(label),
          ),
        ),
      );
}

class SearchField extends StatelessWidget {
  const SearchField({super.key, required this.hint, required this.onChanged});
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final none = OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.md), borderSide: BorderSide.none);
    return TextField(
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: context.text.bodyLarge,
      decoration: InputDecoration(
        isDense: true,
        prefixIcon: Icon(Icons.search_rounded, color: t.textTertiary),
        hintText: hint,
        filled: true,
        fillColor: t.surfaceMuted,
        border: none,
        enabledBorder: none,
        focusedBorder: none.copyWith(borderSide: BorderSide(color: t.accent, width: 1.4)),
        contentPadding: const EdgeInsets.symmetric(vertical: 13),
      ),
    );
  }
}

/// Horizontal single-select filter chips.
class FilterBar<T> extends StatelessWidget {
  const FilterBar({super.key, required this.values, required this.selected, required this.label, required this.onSelected});
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.page),
        itemCount: values.length,
        separatorBuilder: (_, _) => const SizedBox(width: Space.sm),
        itemBuilder: (_, i) {
          final v = values[i];
          final on = v == selected;
          return AnimatedContainer(
            duration: Motion.medium,
            curve: Motion.enter,
            decoration: BoxDecoration(
              color: on ? t.text : t.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: on ? t.text : t.border),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () {
                Motion.tick();
                onSelected(v);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                child: Text(
                  label(v),
                  style: context.text.labelMedium?.copyWith(color: on ? t.bg : t.textSecondary, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A two-option or multi-option pill switch.
class Segmented<T> extends StatelessWidget {
  const Segmented({super.key, required this.values, required this.selected, required this.label, required this.onChanged});
  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // The selected thumb must read as raised: lighter than the track in both themes.
    final dark = Theme.of(context).brightness == Brightness.dark;
    final thumb = dark ? t.border : t.surface;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: t.surfaceMuted, borderRadius: BorderRadius.circular(Radii.md)),
      child: Row(
        children: [
          for (final v in values)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (v != selected) Motion.tick();
                  onChanged(v);
                },
                child: AnimatedContainer(
                  duration: Motion.medium,
                  curve: Motion.enter,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: v == selected ? thumb : Colors.transparent,
                    borderRadius: BorderRadius.circular(Radii.sm + 1),
                    border: Border.all(color: v == selected && !dark ? t.border : Colors.transparent),
                  ),
                  child: Text(
                    label(v),
                    style: context.text.labelMedium?.copyWith(
                      color: v == selected ? t.text : t.textSecondary,
                      fontWeight: v == selected ? FontWeight.w600 : FontWeight.w500,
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

/// Field label shown above custom inputs (keeps visible labels everywhere).
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Space.sm, left: 2),
        child: Text(text, style: context.text.labelMedium),
      );
}

class Note extends StatelessWidget {
  const Note({super.key, required this.text, required this.icon, this.tone});
  final String text;
  final IconData icon;

  /// danger | warning | null (neutral)
  final String? tone;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final (fg, bg) = switch (tone) {
      'danger' => (t.danger, t.dangerSoft),
      'warning' => (t.warning, t.warningSoft),
      _ => (t.textSecondary, t.surfaceMuted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(Radii.md)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: Space.sm),
          Expanded(child: Text(text, style: context.text.bodyMedium?.copyWith(color: fg))),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Feedback
// ---------------------------------------------------------------------------

Future<bool> confirm(BuildContext context, {required String title, required String message, String action = 'Delete'}) async {
  final t = context.tokens;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Cancel', style: TextStyle(color: t.textSecondary))),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action, style: TextStyle(color: t.danger))),
      ],
    ),
  );
  return ok ?? false;
}

/// A short message at the bottom. With [actionLabel], e.g. "Undo", it stays a little longer.
void toast(BuildContext context, String message, {String? actionLabel, VoidCallback? onAction}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      duration: Duration(seconds: actionLabel == null ? 3 : 5),
      action: actionLabel == null ? null : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
    ));
}
