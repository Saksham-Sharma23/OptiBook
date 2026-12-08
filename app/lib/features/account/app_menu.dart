import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/auth/auth_service.dart';
import '../../data/providers.dart';
import '../../widgets/rx_mark.dart';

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

/// The side menu opened from each tab's ☰ button.
class AppMenu extends ConsumerWidget {
  const AppMenu({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final user = signedInUser(ref);
    final shop = ref.watch(settingsProvider).value;

    void open(String path) {
      Navigator.pop(context); // close the menu first
      context.push(path);
    }

    Widget item(Object icon, String label, String path) => ListTile(
      leading: IconTheme.merge(
        data: IconThemeData(color: t.textSecondary),
        child: icon is IconData ? Icon(icon) : icon as Widget,
      ),
      title: Text(label, style: context.text.titleSmall),
      contentPadding: const EdgeInsets.symmetric(horizontal: Space.xl),
      minTileHeight: 52,
      onTap: () => open(path),
    );

    return Drawer(
      backgroundColor: t.surface,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AccountAvatar(radius: 26),
                  const SizedBox(height: Space.md),
                  Text(
                    user == null ? 'Not signed in' : displayName(user),
                    style: context.text.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    user == null ? 'Demo mode · sample data' : (shop?.name ?? ''),
                    style: context.text.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Divider(color: t.border, height: 1),
            const SizedBox(height: Space.sm),
            item(const RxMark(), 'Prescriptions', '/prescriptions'),
            item(Icons.sell_outlined, 'Price list', '/price-list'),
            item(Icons.calculate_outlined, 'Power calculator', '/calculator'),
            item(Icons.person_outline_rounded, 'Profile', '/profile'),
            item(Icons.settings_outlined, 'Settings', '/settings'),
            item(Icons.info_outline_rounded, 'About us', '/about'),
          ],
        ),
      ),
    );
  }
}
