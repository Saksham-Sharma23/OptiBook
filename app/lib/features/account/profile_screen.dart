import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/device_data.dart';
import '../../data/photos/photo_sync.dart';
import '../../data/providers.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart' show confirm;
import 'app_menu.dart';

/// Who is signed in, to which shop, and the account actions (sign out, delete).
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    final user = signedInUser(ref);
    final shop = ref.watch(settingsProvider).value;
    final drive = ref.watch(photoSyncProvider).connected == true;
    final name = user == null ? '' : displayName(user);

    return ClarityPage(
      children: [
        const SizedBox(height: 8),
        Center(child: InitialsAvatar(name: name, size: 96, ink: true)),
        const SizedBox(height: 14),
        Text(
          user == null ? 'Not signed in' : name,
          textAlign: TextAlign.center,
          style: inter(26, c.ink, weight: FontWeight.w700, spacing: -0.7),
        ),
        if (user?.email != null && user!.email != name) ...[
          const SizedBox(height: 3),
          Text(user.email!, textAlign: TextAlign.center, style: inter(15, c.secondary)),
        ],
        if (user != null) ...[
          const SizedBox(height: 10),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(999)),
              child: Text('Owner', style: inter(13, c.accentText, weight: FontWeight.w600)),
            ),
          ),
        ],
        const SizedBox(height: 24),
        if (user == null) ...[
          const ClarityNotice(
            text:
                'You are trying OptiBook with sample data. Nothing you add is kept. '
                'Sign in to set up your shop and save its data.',
          ),
          const SizedBox(height: 16),
          ClarityButton(
            label: 'Sign in',
            kind: ClarityButtonKind.ink,
            onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
          ),
        ] else ...[
          const ClaritySectionLabel('Account', top: 0),
          ClarityGroup(
            children: [
              ClarityRow(title: 'Signed in with', value: user.usesPassword ? 'Email and password' : 'Google'),
              ClarityRow(
                title: 'Shop',
                value: shop?.name ?? '',
                chevron: true,
                onTap: () => context.push('/settings/shop'),
              ),
              ClarityRow(
                title: 'Photos saved to',
                value: drive ? 'Google Drive' : 'Not connected',
                chevron: !drive,
                onTap: drive ? null : () => context.push('/settings'),
              ),
            ],
          ),
          const SizedBox(height: 22),
          ClarityGroup(
            children: [
              ClarityRow(
                title: 'Sign out',
                titleColor: c.accentText,
                titleWeight: FontWeight.w500,
                subtitle: 'Removes this shop’s data from this phone only',
                onTap: () => signOutSafely(context, ref),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClarityGroup(
            children: [
              ClarityRow(
                title: 'Delete shop and account',
                titleColor: c.due,
                titleWeight: FontWeight.w500,
                subtitle: 'Deletes all of this shop’s data for good',
                onTap: () => context.push('/settings/delete-shop'),
              ),
            ],
          ),
        ],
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
