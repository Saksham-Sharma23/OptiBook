import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clarity.dart';
import '../core/router.dart' show shellScaffoldKey;
import 'common.dart' show SyncChip;

/// The top of a redesigned tab: ☰ (the side menu, the same on every tab) on
/// the left, the tab's own buttons on the right, and its big title below.
class TabHeader extends StatelessWidget {
  const TabHeader({super.key, required this.title, this.actions = const []});
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 48,
            child: Row(children: [const MenuButton(), const Spacer(), const SyncChip(), ...actions]),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 10, top: 2),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: inter(32, c.ink, weight: FontWeight.w700, spacing: -1, height: 1.15),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// ☰: opens the side menu, which the shell draws over the whole app.
class MenuButton extends StatelessWidget {
  const MenuButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Menu',
    onPressed: () => shellScaffoldKey.currentState?.openDrawer(),
    icon: MenuGlyph(color: Clarity.of(context).ink),
  );
}

/// The blue pill for a tab's main action, e.g. "+ Add" on Customers.
class PillButton extends StatelessWidget {
  const PillButton({super.key, required this.label, required this.icon, required this.onPressed, this.tooltip});
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    final button = FilledButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      label: Text(label),
      style: FilledButton.styleFrom(
        backgroundColor: c.accent,
        foregroundColor: c.onAccent,
        elevation: 0,
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.fromLTRB(12, 0, 16, 0),
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: const StadiumBorder(),
        textStyle: inter(15, c.onAccent, weight: FontWeight.w600),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip, child: button);
  }
}

/// The round + in the bottom-right corner of Home and Orders, within easy
/// reach of the thumb. Opens a new order.
class NewOrderButton extends StatelessWidget {
  const NewOrderButton({super.key});

  @override
  Widget build(BuildContext context) => RoundAddButton(label: 'New order', onTap: () => context.push('/bills/new'));
}

/// A flat round blue + (no glow, no shadow) for a page's main "new" action.
class RoundAddButton extends StatelessWidget {
  const RoundAddButton({super.key, required this.label, required this.onTap});

  /// What it makes, for the tooltip and screen readers, e.g. "New Rx".
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: SizedBox(
          width: 60,
          height: 60,
          child: Material(
            color: c.accent,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Icon(Icons.add_rounded, size: 30, color: c.onAccent),
            ),
          ),
        ),
      ),
    );
  }
}
