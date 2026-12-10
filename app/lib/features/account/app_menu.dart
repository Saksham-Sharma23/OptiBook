import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/theme.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/auth/auth_service.dart';
import '../../data/providers.dart';
import '../../data/sync_status.dart';
import 'about_screen.dart' show packageInfoProvider;

/// The signed-in person, or null in demo mode.
AuthUser? signedInUser(WidgetRef ref) {
  final stage = ref.watch(authControllerProvider);
  return stage is SignedIn ? stage.user : null;
}

/// What to call the person: their name, else their email.
String displayName(AuthUser user) =>
    (user.name?.trim().isNotEmpty ?? false) ? user.name!.trim() : (user.email ?? 'Signed in');

/// A round avatar with the person's initial; a person icon in demo mode.
class AccountAvatar extends ConsumerWidget {
  const AccountAvatar({super.key, this.radius = 20});
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final user = signedInUser(ref);
    final name = user == null ? '' : displayName(user);
    return CircleAvatar(
      radius: radius,
      backgroundColor: t.accentSoft,
      child: name.isEmpty
          ? Icon(Icons.person_outline_rounded, color: t.accent, size: radius)
          : Text(
              name.characters.first.toUpperCase(),
              style: TextStyle(color: t.accent, fontWeight: FontWeight.w700, fontSize: radius * 0.85),
            ),
    );
  }
}

/// The side menu opened from each tab's ☰ button: who is signed in, the
/// shop's tools, and the account's pages, with the save status at the foot.
class AppMenu extends ConsumerWidget {
  const AppMenu({super.key});

  /// How wide the menu is, leaving a strip of the page showing beside it.
  static const width = 308.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final user = signedInUser(ref);
    final shop = ref.watch(settingsProvider).value;

    void open(String path) {
      Navigator.pop(context); // close the menu first
      context.push(path);
    }

    // Each item has its own coloured tile, so the eye finds it without reading.
    Widget item(String label, Color tile, Widget icon, String path) =>
        _MenuRow(label: label, tile: tile, icon: icon, onTap: () => open(path));
    const white = Colors.white;

    return Drawer(
      width: width,
      backgroundColor: c.ground,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shadowColor: Colors.transparent,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.horizontal(right: Radius.circular(CRadius.sheet))),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Who is signed in. Opens Profile.
              Semantics(
                button: true,
                label: user == null ? 'Not signed in. Profile' : '${displayName(user)}. Profile',
                excludeSemantics: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(CRadius.card),
                  onTap: () => open('/profile'),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 20),
                    child: Row(
                      children: [
                        InitialsAvatar(name: user == null ? '' : displayName(user), size: 56, ink: true),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user == null ? 'Not signed in' : displayName(user),
                                style: inter(18, c.ink, weight: FontWeight.w600, spacing: -0.2),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                user == null ? 'Demo mode · sample data' : (shop?.name ?? ''),
                                style: inter(14, c.secondary),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // The rows scroll on a short screen; the save status stays at the foot.
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ClarityGroup(
                        indent: 60,
                        children: [
                          item(
                            'Prescriptions',
                            const Color(0xFF1E4FD8),
                            const LensMark(size: 22, color: white),
                            '/prescriptions',
                          ),
                          item(
                            'Price list',
                            const Color(0xFF137A4B),
                            const Icon(Icons.sell_outlined, size: 19, color: white),
                            '/price-list',
                          ),
                          item(
                            'Power calculator',
                            const Color(0xFF3E3E45),
                            const Icon(Icons.calculate_outlined, size: 20, color: white),
                            '/calculator',
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      ClarityGroup(
                        indent: 60,
                        children: [
                          item(
                            'Profile',
                            const Color(0xFFB4651F),
                            const Icon(Icons.person_outline_rounded, size: 20, color: white),
                            '/profile',
                          ),
                          item(
                            'Settings',
                            const Color(0xFF6B6B73),
                            const Icon(Icons.settings_outlined, size: 20, color: white),
                            '/settings',
                          ),
                          item(
                            'About us',
                            dark ? const Color(0xFF48484F) : const Color(0xFF111114),
                            const Icon(Icons.info_outline_rounded, size: 20, color: white),
                            '/about',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const _SaveStatus(),
              const SizedBox(height: 14),
              const _Brand(),
            ],
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.label, required this.tile, required this.icon, required this.onTap});
  final String label;
  final Color tile;
  final Widget icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Clarity.of(context);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: tile, borderRadius: BorderRadius.circular(9)),
                child: icon,
              ),
              const SizedBox(width: 14),
              Expanded(child: Text(label, style: inter(16, c.ink))),
              Icon(Icons.chevron_right_rounded, size: 22, color: c.secondary.withValues(alpha: 0.6)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Whether every change has reached the cloud. Tapping a waiting status says
/// what that means.
class _SaveStatus extends ConsumerWidget {
  const _SaveStatus();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    final demo = ref.watch(authControllerProvider) is DemoMode;
    final status = ref.watch(syncStatusProvider);
    final (dot, text) = demo
        ? (c.waiting, 'Sample data · nothing is kept')
        : status.waiting
        ? (c.waiting, status.pending > 0 ? '${status.label} to save' : 'Changes waiting to save')
        : (c.paid, 'All changes saved');
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: inter(14, c.secondary))),
        ],
      ),
    );
    if (demo || !status.waiting) return row;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Not saved to the cloud yet'),
          content: Text(status.explanation),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
        ),
      ),
      child: row,
    );
  }
}

/// The OptiBook mark and the app's version, at the foot of the menu.
class _Brand extends ConsumerWidget {
  const _Brand();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    final version = ref.watch(packageInfoProvider).value?.version;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          const AppMarkTile(size: 28, shadow: false),
          const SizedBox(width: 10),
          Text('OptiBook', style: inter(14, c.ink, weight: FontWeight.w600)),
          if (version != null) ...[const SizedBox(width: 8), Text(version, style: inter(13, c.secondary))],
        ],
      ),
    );
  }
}
