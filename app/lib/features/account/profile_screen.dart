import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/device_data.dart';
import '../../data/photos/photo_sync.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import 'app_menu.dart';

/// Who is signed in, to which shop, and the account actions (sign out, delete).
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final user = signedInUser(ref);
    final shop = ref.watch(settingsProvider).value;
    Widget icon(IconData i) => Icon(i, color: t.textSecondary);

    return PageScaffold(
      title: 'Profile',
      large: false,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          sliver: SliverList.list(
            children: [
              Center(child: const AccountAvatar(radius: 40)),
              const SizedBox(height: Space.md),
              Center(
                child: Text(
                  user == null ? 'Not signed in' : displayName(user),
                  style: context.text.titleLarge,
                  textAlign: TextAlign.center,
                ),
              ),
              if (user?.email != null && user!.email != displayName(user))
                Center(child: Text(user.email!, style: context.text.bodyMedium)),
              const SizedBox(height: Space.lg),
              if (user == null) ...[
                const Note(
                  icon: Icons.info_outline_rounded,
                  tone: 'warning',
                  text:
                      'You are trying OptiBook with sample data. Nothing you add is kept. '
                      'Sign in to set up your shop and save its data.',
                ),
                const SizedBox(height: Space.lg),
                FilledButton(
                  onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
                  child: const Text('Sign in'),
                ),
              ] else ...[
                const SectionLabel('Account', top: 0),
                Group(
                  children: [
                    GroupRow(
                      leading: icon(Icons.alternate_email_rounded),
                      title: user.email ?? '—',
                      subtitle: user.usesPassword ? 'Signs in with email and password' : 'Signs in with Google',
                    ),
                    GroupRow(leading: icon(Icons.badge_outlined), title: 'Owner', subtitle: 'Your role in this shop'),
                  ],
                ),
                const SectionLabel('Shop'),
                Group(
                  children: [
                    GroupRow(
                      leading: icon(Icons.storefront_outlined),
                      title: shop?.name ?? '',
                      subtitle: [shop?.phone, shop?.address].where((s) => s != null && s.isNotEmpty).join('  ·  '),
                      chevron: true,
                      onTap: () => context.push('/settings/shop'),
                    ),
                  ],
                ),
                const SectionLabel('Account access'),
                Group(
                  children: [
                    GroupRow(
                      leading: Icon(Icons.logout_rounded, color: t.danger),
                      title: 'Sign out',
                      subtitle: 'Removes this shop’s data from this phone',
                      onTap: () => signOutSafely(context, ref),
                    ),
                    GroupRow(
                      leading: Icon(Icons.delete_forever_outlined, color: t.danger),
                      title: 'Delete shop and account',
                      subtitle: 'Deletes all of this shop’s data for good',
                      chevron: true,
                      onTap: () => context.push('/settings/delete-shop'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Sign-out wipes this phone, so first make sure nothing is lost: changes still
/// waiting for the internet, or photos not yet in Google Drive.
Future<void> signOutSafely(BuildContext context, WidgetRef ref) async {
  final synced = await ref.read(deviceDataProvider).allSynced();
  final photos = ref.read(photoSyncProvider).pending;
  if (!context.mounted) return;
  final warnings = [
    if (!synced) 'Some changes haven’t reached the cloud yet.',
    if (photos > 0)
      '$photos prescription photo${photos == 1 ? ' hasn’t' : 's haven’t'} been backed up to Google Drive.',
  ];
  final ok = await confirm(
    context,
    title: warnings.isEmpty ? 'Sign out?' : 'Sign out and lose changes?',
    message: warnings.isEmpty
        ? 'This shop’s data is removed from this phone. It stays safe in the cloud, and you can sign in again any time.'
        : '${warnings.join(' ')} Signing out now deletes them from this phone. Connect to the internet and wait a '
              'moment to keep them.',
    action: warnings.isEmpty ? 'Sign out' : 'Sign out anyway',
  );
  if (!ok) return;
  await ref.read(authControllerProvider.notifier).signOut();
}
