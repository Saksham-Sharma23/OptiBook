import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clarity.dart' show CRadius, Clarity, ClarityGroup, MenuGlyph, inter;
import '../core/telemetry.dart';
import 'clarity_page.dart' show ClarityBackButton, IconTile;
import '../core/motion.dart';
import '../core/theme.dart';
import '../data/auth/auth_controller.dart';
import '../data/models/bill.dart';
import '../data/models/parse.dart' show BadRecord;
import '../data/sync_status.dart';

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
    this.onMenu,
    this.controller,
    this.onRefresh,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final List<Widget> slivers;
  final Widget? fab;
  final Widget? bottomBar;

  /// Large title for top-level tabs, medium for detail and form pages.
  final bool large;

  /// Shows a ☰ button in place of the back button, which calls this.
  final VoidCallback? onMenu;

  /// For pages that move the scroll position themselves.
  final ScrollController? controller;

  /// Pull down to refresh, for figures that aren't live (e.g. Home's totals).
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final menu = onMenu == null
        ? null
        // The same ☰ glyph as the redesigned tabs, so the menu looks alike everywhere.
        : IconButton(
            tooltip: 'Menu',
            icon: MenuGlyph(color: Clarity.of(context).ink),
            onPressed: onMenu,
          );
    // A single pinned row: the title sits beside the ☰ / back button rather
    // than in a tall collapsing header, so the page starts right below the
    // status bar instead of under an empty band.
    final hasLeading = menu != null || (ModalRoute.of(context)?.impliesAppBarDismissal ?? false);
    // Tabs sit under the fixed OPTIBOOK bar, so their titles are one step
    // below it: bold, but not a second headline.
    final titleStyle = large
        ? context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w700)
        : context.text.titleLarge;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bar = SliverAppBar(
      pinned: true,
      leading: menu,
      toolbarHeight: kToolbarHeight,
      titleSpacing: hasLeading ? Space.xs : Space.page,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      titleTextStyle: titleStyle,
      actions: [
        const SyncChip(),
        ...actions,
        SizedBox(width: large ? Space.sm : Space.xs),
      ],
      backgroundColor: t.bg,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 1,
      shadowColor: Colors.black.withValues(alpha: dark ? 0.5 : 0.15),
    );
    // On the tabs the page runs on under the floating bottom bar, which adds
    // its height to the padding but not to the system's view padding (which
    // is all the floating button allows for). Lift the button by the bar.
    final mq = MediaQuery.of(context);
    final barInset = (mq.padding.bottom - mq.viewPadding.bottom).clamp(0.0, double.infinity);
    final scroll = CustomScrollView(
      controller: controller,
      // Pull-to-refresh needs the page to scroll even when it fits on screen.
      physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
      slivers: [
        bar,
        const DemoBanner(),
        if (subtitle != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
              child: Text(subtitle!, style: context.text.bodyMedium),
            ),
          ),
        ...slivers,
        // Room to scroll the last row clear of the floating button, plus,
        // on the tabs, the bottom bar the page now scrolls under.
        SliverToBoxAdapter(
          child: SizedBox(height: 96 + (bottomBar == null ? MediaQuery.paddingOf(context).bottom : 0)),
        ),
      ],
    );
    return Scaffold(
      floatingActionButton: fab == null || barInset == 0
          ? fab
          : Padding(
              padding: EdgeInsets.only(bottom: barInset),
              child: fab,
            ),
      bottomNavigationBar: bottomBar,
      body: onRefresh == null ? scroll : RefreshIndicator(onRefresh: onRefresh!, child: scroll),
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
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(top: BorderSide(color: t.border)),
      ),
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
    this.subtitleLines = 1,
  });
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool chevron;
  final bool dense;

  /// How many lines the subtitle may wrap to before it is cut short.
  final int subtitleLines;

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
                    Text(
                      subtitle!,
                      maxLines: subtitleLines,
                      overflow: TextOverflow.ellipsis,
                      style: context.text.bodyMedium?.copyWith(height: 1.3),
                    ),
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
          Expanded(
            child: Text(label, style: base?.copyWith(color: strong ? t.text : t.textSecondary)),
          ),
          const SizedBox(width: Space.md),
          Text(
            value,
            style: base?.copyWith(
              color: color ?? t.text,
              fontFeatures: tabular,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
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
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: c.fg, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          status.label,
          style: context.text.labelMedium?.copyWith(color: c.fg, fontWeight: FontWeight.w600),
        ),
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
    child: Text(
      label,
      style: context.text.labelMedium?.copyWith(color: fg, fontWeight: FontWeight.w600, fontSize: 12),
    ),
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
    final c = Clarity.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 44),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconTile(
            icon: Icon(icon, color: c.secondary, size: 26),
            color: c.track,
            size: 56,
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: inter(17, c.ink, weight: FontWeight.w600),
          ),
          if (message != null) ...[
            const SizedBox(height: 6),
            Text(message!, textAlign: TextAlign.center, style: inter(14.5, c.secondary, height: 1.45)),
          ],
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

/// Renders loading / error / data for an [AsyncValue] inside a sliver list.
class AsyncSliver<T> extends StatelessWidget {
  const AsyncSliver({super.key, required this.value, required this.builder, this.loading});
  final AsyncValue<T> value;
  final Widget Function(T data) builder;

  /// Placeholder shaped like the content, so it doesn't jump when it arrives.
  /// Defaults to rows of a list.
  final Widget? loading;

  @override
  Widget build(BuildContext context) {
    return value.when(
      data: builder,
      loading: () => SliverToBoxAdapter(child: loading ?? const ListSkeleton()),
      error: (e, st) {
        Telemetry.error(e, st, reason: 'Could not load');
        return SliverToBoxAdapter(
          child: EmptyState(icon: Icons.error_outline, title: 'Couldn’t load this', message: friendlyError(e)),
        );
      },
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
  const FilterBar({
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
                  style: context.text.labelMedium?.copyWith(
                    color: on ? t.bg : t.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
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
  const Segmented({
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
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final (fg, bg) = switch (tone) {
      'danger' => (c.due, c.dueSoft),
      'warning' => (dark ? c.waiting : const Color(0xFF6E3F00), c.waitingSoft),
      _ => (c.secondary, c.track),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 19, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: inter(14, fg, weight: FontWeight.w500, height: 1.4)),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Feedback
// ---------------------------------------------------------------------------

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String action = 'Delete',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => ClarityAlert(
      title: title,
      message: message,
      action: action,
      cancel: 'Cancel',
      danger: RegExp('delete|empty|discard|remove|sign out', caseSensitive: false).hasMatch(action),
    ),
  );
  return ok ?? false;
}

/// "Please wait" in the redesign's look: a spinner and what's happening.
class ProgressDialog extends StatelessWidget {
  const ProgressDialog(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return PopScope(
      canPop: false,
      child: Dialog(
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Row(
            children: [
              SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.4, color: c.accent)),
              const SizedBox(width: 16),
              Expanded(
                child: Text(label, style: inter(16, c.ink, weight: FontWeight.w500)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A question in the redesign's look: title, a line or two, then the answer as
/// a full-width button (red when it destroys something) above a quiet cancel.
/// Pops true for [action], false for [cancel].
class ClarityAlert extends StatelessWidget {
  const ClarityAlert({
    super.key,
    required this.title,
    required this.message,
    required this.action,
    required this.cancel,
    this.danger = false,
  });
  final String title;
  final String message;
  final String action;
  final String cancel;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = danger ? c.due : c.accent;
    // The dark theme's red is light, so it takes dark text.
    final fg = danger && dark ? const Color(0xFF1F0B09) : Colors.white;
    return Dialog(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: inter(19, c.ink, weight: FontWeight.w700)),
            ),
            const SizedBox(height: 8),
            Text(message, style: inter(15, c.secondary, height: 1.45)),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: bg,
                foregroundColor: fg,
                elevation: 0,
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                textStyle: inter(16, fg, weight: FontWeight.w600),
              ),
              child: Text(action),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              style: TextButton.styleFrom(
                foregroundColor: c.ink,
                minimumSize: const Size.fromHeight(46),
                textStyle: inter(16, c.ink, weight: FontWeight.w500),
              ),
              child: Text(cancel),
            ),
          ],
        ),
      ),
    );
  }
}

/// A short message at the bottom. With [actionLabel], e.g. "Undo", it stays a little longer.
void toast(BuildContext context, String message, {String? actionLabel, VoidCallback? onAction}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: Duration(seconds: actionLabel == null ? 3 : 5),
        action: actionLabel == null ? null : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
      ),
    );
}

// ---------------------------------------------------------------------------
// Errors, loading and progress
// ---------------------------------------------------------------------------

/// A message people can act on, instead of an exception's text. Log the error itself.
String friendlyError(Object e) {
  if (e is BillConflict) return e.toString();
  if (e is BadRecord) return 'This record is damaged and can’t be shown. The problem has been reported.';
  final code = e is FirebaseException ? e.code : '';
  return switch (code) {
    'permission-denied' => 'This account doesn’t have access. Try signing out and in again.',
    'unavailable' ||
    'deadline-exceeded' => 'No internet connection, and this isn’t saved on the phone yet. Connect and try again.',
    'resource-exhausted' => 'Today’s free limit is used up. Please try again later today.',
    'failed-precondition' => 'The database is being updated. Please try again in a few minutes.',
    _ =>
      e is TimeoutException
          ? 'This is taking too long. Check the internet connection and try again.'
          : 'Something went wrong. Please try again.',
  };
}

/// Grey placeholder block shown while content loads.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 14, this.radius = 8});
  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(color: Clarity.of(context).track, borderRadius: BorderRadius.circular(radius)),
  );
}

/// Placeholder for a grouped list while it loads (instead of a lone spinner).
class ListSkeleton extends StatelessWidget {
  const ListSkeleton({super.key, this.rows = 5});
  final int rows;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Loading',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
        child: ClarityGroup(
          children: [
            for (var i = 0; i < rows; i++)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    SkeletonBox(width: 40, height: 40, radius: 20),
                    SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [SkeletonBox(width: 160), SizedBox(height: 8), SkeletonBox(width: 100, height: 12)],
                      ),
                    ),
                    SkeletonBox(width: 56),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A page shell for loading, error and not-found states: "‹ Back" at the top.
class _StatePage extends StatelessWidget {
  const _StatePage({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Scaffold(
      backgroundColor: c.ground,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 12, 0),
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [if (ModalRoute.of(context)?.impliesAppBarDismissal ?? false) const ClarityBackButton()],
                ),
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

/// A detail page while its record loads: its title and cards as soft blocks.
class DetailSkeletonPage extends StatelessWidget {
  const DetailSkeletonPage({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    Widget block(double h, [double r = CRadius.card]) => Container(
      height: h,
      decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(r)),
    );
    return _StatePage(
      child: Semantics(
        label: 'Loading',
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          children: [
            const Align(alignment: Alignment.centerLeft, child: SkeletonBox(width: 170, height: 30)),
            const SizedBox(height: 10),
            const Align(alignment: Alignment.centerLeft, child: SkeletonBox(width: 120, height: 14)),
            const SizedBox(height: 22),
            block(150, CRadius.hero),
            const SizedBox(height: 12),
            block(68),
            const SizedBox(height: 26),
            block(180),
          ],
        ),
      ),
    );
  }
}

/// A missing record, or one that couldn't be loaded, in the middle of the page.
class _StateMessage extends StatelessWidget {
  const _StateMessage({required this.icon, required this.title, this.message});
  final IconData icon;
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) => _StatePage(
    child: Center(
      child: SingleChildScrollView(
        child: EmptyState(icon: icon, title: title, message: message),
      ),
    ),
  );
}

/// Loading, not-found and error states for a detail page whose record comes from
/// [value]. [builder] runs only once the record has loaded, so "not found" never
/// flashes while it is still on its way.
Widget detailPage<T extends Object>({
  required AsyncValue<T?> value,
  required String notFound,
  required IconData icon,
  required Widget Function(T item) builder,
}) {
  final item = value.value;
  if (item != null) return builder(item);
  if (value.hasError) {
    Telemetry.error(value.error ?? 'unknown error', value.stackTrace, reason: 'Could not load record');
    return _StateMessage(
      icon: Icons.cloud_off_rounded,
      title: 'Couldn’t load this',
      message: friendlyError(value.error!),
    );
  }
  if (value.isLoading) return const DetailSkeletonPage();
  return _StateMessage(icon: icon, title: notFound, message: 'It may have been deleted. Look in Trash in Settings.');
}

/// Runs [task] behind a small "please wait" dialog, so a slow step (building a PDF,
/// moving to Trash) can't be tapped twice and never leaves a spinner behind.
/// Shows a friendly toast if it fails. Returns true on success.
Future<bool> runWithProgress(BuildContext context, String label, Future<void> Function() task) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.maybeOf(context);
  var open = true;
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (ctx) => ProgressDialog(label),
    ).whenComplete(() => open = false),
  );
  try {
    await task();
    return true;
  } catch (e, st) {
    Telemetry.error(e, st, reason: '$label failed');
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(friendlyError(e))));
    return false;
  } finally {
    if (open) navigator.pop();
  }
}

// ---------------------------------------------------------------------------
// Unsaved changes
// ---------------------------------------------------------------------------

/// Asks before leaving a form with unsaved changes (Back button, back gesture or
/// the app bar's back arrow). [hasChanges] is checked at that moment. A successful
/// save leaves with `context.pop()` / `pushReplacement`, which skip the question.
class UnsavedChangesGuard extends StatelessWidget {
  const UnsavedChangesGuard({super.key, required this.hasChanges, required this.child});
  final bool Function() hasChanges;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (!hasChanges() || await confirmDiscard(context)) navigator.pop();
      },
      child: child,
    );
  }
}

Future<bool> confirmDiscard(BuildContext context) async {
  final discard = await showDialog<bool>(
    context: context,
    builder: (ctx) => const ClarityAlert(
      title: 'Discard changes?',
      message: 'What you entered on this page hasn’t been saved.',
      action: 'Discard',
      cancel: 'Keep editing',
      danger: true,
    ),
  );
  return discard ?? false;
}

// ---------------------------------------------------------------------------
// Sync and demo status
// ---------------------------------------------------------------------------

/// "3 waiting" in the page header while changes haven't reached the cloud. It
/// appears only if waiting lasts a couple of seconds, so a normal online save
/// doesn't flash it.
class SyncChip extends ConsumerStatefulWidget {
  const SyncChip({super.key});

  @override
  ConsumerState<SyncChip> createState() => _SyncChipState();
}

class _SyncChipState extends ConsumerState<SyncChip> {
  static const _delay = Duration(seconds: 2);
  Timer? _timer;
  bool _show = false;

  void _update(bool waiting) {
    if (!waiting) {
      _timer?.cancel();
      _timer = null;
      if (_show) setState(() => _show = false);
    } else if (!_show && _timer == null) {
      _timer = Timer(_delay, () {
        _timer = null;
        if (mounted && ref.read(syncStatusProvider).waiting) setState(() => _show = true);
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _update(ref.read(syncStatusProvider).waiting);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(syncStatusProvider, (_, next) => _update(next.waiting));
    final status = ref.watch(syncStatusProvider);
    return AnimatedSwitcher(
      duration: Motion.medium,
      child: !_show
          ? const SizedBox.shrink()
          : Semantics(
              key: const ValueKey('sync-chip'),
              button: true,
              label: '${status.label}. Changes not yet saved to the cloud',
              child: Padding(
                padding: const EdgeInsets.only(right: Space.xs),
                child: Material(
                  color: Clarity.of(context).waitingSoft,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        icon: Icon(Icons.cloud_upload_outlined, color: Clarity.of(context).waiting),
                        title: const Text('Waiting for internet'),
                        content: Text(status.explanation),
                        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.cloud_upload_outlined, size: 16, color: Clarity.of(context).waiting),
                          const SizedBox(width: 6),
                          Text(status.label, style: inter(13, Clarity.of(context).waiting, weight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Shows [child] only once it has been on screen for [delay]; until then, nothing.
/// For notices about something that usually sorts itself out in a moment (a new
/// record's permanent number arrives about a second after saving when online).
class AfterDelay extends StatefulWidget {
  const AfterDelay({super.key, required this.child, this.delay = const Duration(seconds: 3)});
  final Widget child;
  final Duration delay;

  @override
  State<AfterDelay> createState() => _AfterDelayState();
}

class _AfterDelayState extends State<AfterDelay> {
  Timer? _timer;
  bool _show = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.delay, () {
      if (mounted) setState(() => _show = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: Motion.medium,
    curve: Motion.enter,
    alignment: Alignment.topCenter,
    child: _show ? widget.child : const SizedBox(width: double.infinity),
  );
}

/// Strip under the page title while exploring sample data, which isn't kept.
class DemoBanner extends ConsumerWidget {
  const DemoBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(authControllerProvider) is! DemoMode) return const SliverToBoxAdapter(child: SizedBox.shrink());
    final t = context.tokens;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
        child: Container(
          padding: const EdgeInsets.fromLTRB(Space.md, Space.xs, Space.xs, Space.xs),
          decoration: BoxDecoration(color: t.warningSoft, borderRadius: BorderRadius.circular(Radii.md)),
          child: Row(
            children: [
              Icon(Icons.science_outlined, size: 18, color: t.warning),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  'Sample data. Nothing you add is kept.',
                  style: context.text.labelMedium?.copyWith(color: t.text, fontWeight: FontWeight.w500),
                ),
              ),
              TextButton(
                onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
                child: const Text('Sign in'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows a snackbar whenever the cloud refuses a change (rules, quota). Firestore
/// has already undone it on the phone, so without this it would vanish silently.
class WriteFailureListener extends StatefulWidget {
  const WriteFailureListener({super.key, required this.messengerKey, required this.child});
  final GlobalKey<ScaffoldMessengerState> messengerKey;
  final Widget child;

  @override
  State<WriteFailureListener> createState() => _WriteFailureListenerState();
}

class _WriteFailureListenerState extends State<WriteFailureListener> {
  StreamSubscription<WriteFailure>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = WriteTracker.instance.failures.listen((f) {
      widget.messengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(f.message), duration: const Duration(seconds: 8), showCloseIcon: true));
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
