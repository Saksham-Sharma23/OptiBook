import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/secure_window.dart';
import '../../core/theme.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/device_data.dart';
import '../../data/photos/photo_sync.dart';
import '../../data/providers.dart';
import '../lock/app_lock.dart';
import '../../widgets/common.dart';
import 'export_data.dart';

/// App-wide theme choice (system / light / dark).
final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system;
  void set(ThemeMode m) => state = m;
}

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final shop = ref.watch(settingsProvider).value;
    final counts = ref.watch(recordCountsProvider).value;
    String n(int? v) => counts == null ? '…' : (v == null ? 'Offline' : '$v');
    final demo = ref.watch(isDemoProvider);
    final mode = ref.watch(themeModeProvider);
    final stage = ref.watch(authControllerProvider);
    final lock = ref.watch(appLockProvider);
    final account = stage is SignedIn ? (stage.user.email ?? stage.user.name ?? 'Signed in') : null;

    Widget icon(IconData i) => Icon(i, color: t.textSecondary);

    return PageScaffold(
      title: 'Settings',
      large: false,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          sliver: SliverList.list(
            children: [
              const SectionLabel('Account', top: 0),
              Group(
                children: [
                  account == null
                      ? GroupRow(
                          leading: icon(Icons.person_outline_rounded),
                          title: 'Not signed in',
                          subtitle: 'Sign in to save your shop’s data',
                          trailing: Text('Sign in', style: context.text.labelMedium?.copyWith(color: t.accent)),
                          onTap: () => ref.read(authControllerProvider.notifier).signOut(),
                        )
                      : GroupRow(
                          leading: icon(Icons.account_circle_outlined),
                          title: account,
                          subtitle: 'Owner',
                        ),
                ],
              ),
              const SectionLabel('Shop'),
              Group(
                children: [
                  GroupRow(
                    leading: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: t.accentSoft, borderRadius: BorderRadius.circular(Radii.md)),
                      child: Icon(Icons.storefront_outlined, color: t.accent),
                    ),
                    title: shop?.name ?? '',
                    subtitle: [shop?.phone, shop?.address].where((s) => s != null && s.isNotEmpty).join('  ·  '),
                    chevron: true,
                    onTap: () => context.push('/settings/shop'),
                  ),
                  GroupRow(
                    leading: icon(Icons.tag_rounded),
                    title: 'Bill and Rx numbers',
                    subtitle: '${shop?.billPrefix ?? 'INV'}-0001  ·  ${shop?.rxPrefix ?? 'RX'}-0001',
                    chevron: true,
                    onTap: () => context.push('/settings/shop'),
                  ),
                ],
              ),
              const SectionLabel('Appearance'),
              Segmented<ThemeMode>(
                values: const [ThemeMode.system, ThemeMode.light, ThemeMode.dark],
                selected: mode,
                label: (m) => switch (m) {
                  ThemeMode.system => 'Automatic',
                  ThemeMode.light => 'Light',
                  ThemeMode.dark => 'Dark',
                },
                onChanged: (m) => ref.read(themeModeProvider.notifier).set(m),
              ),
              if (account != null) ...[
                const SectionLabel('Photo backup'),
                Group(children: [_DriveRow()]),
              ],
              const SectionLabel('Tools'),
              Group(
                children: [
                  GroupRow(
                    leading: icon(Icons.calculate_outlined),
                    title: 'Power calculator',
                    subtitle: 'Transposition and reading power',
                    chevron: true,
                    onTap: () => context.push('/calculator'),
                  ),
                  GroupRow(
                    leading: icon(Icons.lock_outline_rounded),
                    title: 'App lock',
                    subtitle: 'Fingerprint or phone PIN after 1 minute away',
                    trailing: Switch(
                      value: lock.enabled,
                      onChanged: (on) async {
                        final ok = await ref.read(appLockProvider.notifier).setEnabled(on);
                        if (!ok && on && context.mounted) {
                          toast(context, 'Set up a screen lock or fingerprint on this phone first.');
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SectionLabel('Privacy'),
              Group(
                children: [
                  GroupRow(
                    leading: icon(Icons.visibility_off_outlined),
                    title: 'Hide in recent apps',
                    subtitle: 'Also blocks screenshots',
                    trailing: Switch(
                      value: ref.watch(hideInRecentsProvider),
                      onChanged: (on) => ref.read(hideInRecentsProvider.notifier).set(on),
                    ),
                  ),
                ],
              ),
              const SectionLabel('Data'),
              Panel(
                padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
                child: Column(
                  children: [
                    KeyValue('Customers', n(counts?.customers), padding: 7),
                    KeyValue('Prescriptions', n(counts?.prescriptions), padding: 7),
                    KeyValue('Bills', n(counts?.bills), padding: 7),
                  ],
                ),
              ),
              const SizedBox(height: Space.md),
              Group(
                children: [
                  GroupRow(
                    leading: icon(Icons.file_download_outlined),
                    title: 'Export data',
                    subtitle: 'Excel file of all customers, prescriptions and bills',
                    chevron: true,
                    onTap: () => exportData(context, ref),
                  ),
                  GroupRow(
                    leading: icon(Icons.delete_outline_rounded),
                    title: 'Trash',
                    subtitle: 'Deleted records, kept for 30 days',
                    chevron: true,
                    onTap: () => context.push('/settings/trash'),
                  ),
                ],
              ),
              const SizedBox(height: Space.md),
              demo
                  ? const Note(
                      icon: Icons.info_outline_rounded,
                      tone: 'warning',
                      text: 'Demo mode. Sample data kept on this phone only; it resets when the app restarts. '
                          'Sign in to save your shop’s data to the cloud.',
                    )
                  : const Note(
                      icon: Icons.cloud_done_outlined,
                      text: 'Saved to the cloud and available offline. Changes sync automatically when online.',
                    ),
              if (account != null) ...[
                const SectionLabel('Account access'),
                Group(
                  children: [
                    GroupRow(
                      leading: Icon(Icons.logout_rounded, color: t.danger),
                      title: 'Sign out',
                      subtitle: 'Removes this shop’s data from this phone',
                      onTap: () => _signOut(context, ref),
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
              const SizedBox(height: Space.xl),
              Center(child: Text('OptiBook  ·  version 0.3.0', style: context.text.bodySmall)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Sign-out wipes this phone, so first make sure nothing is lost: changes still
/// waiting for the internet, or photos not yet in Google Drive.
Future<void> _signOut(BuildContext context, WidgetRef ref) async {
  final synced = await ref.read(deviceDataProvider).allSynced();
  final photos = ref.read(photoSyncProvider).pending;
  if (!context.mounted) return;
  final warnings = [
    if (!synced) 'Some changes haven’t reached the cloud yet.',
    if (photos > 0) '$photos prescription photo${photos == 1 ? ' hasn’t' : 's haven’t'} been backed up to Google Drive.',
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

/// Google Drive connection and upload status.
class _DriveRow extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final sync = ref.watch(photoSyncProvider);
    final waiting = sync.pending == 0 ? 'All photos backed up' : '${sync.pending} photo${sync.pending == 1 ? '' : 's'} waiting';
    final connected = sync.connected == true;
    return GroupRow(
      leading: Icon(connected ? Icons.cloud_done_outlined : Icons.cloud_outlined, color: connected ? t.success : t.textSecondary),
      title: 'Google Drive',
      subtitle: sync.busy
          ? 'Uploading…'
          : connected
              ? '$waiting · OptiBook/Prescriptions'
              : 'Connect to back up prescription photos${sync.pending > 0 ? ' · $waiting' : ''}',
      trailing: connected
          ? null
          : Text('Connect', style: context.text.labelMedium?.copyWith(color: t.accent)),
      onTap: connected
          ? () => ref.read(photoSyncProvider.notifier).run()
          : () async {
              final ok = await ref.read(photoSyncProvider.notifier).connect();
              if (!ok && context.mounted) toast(context, 'Google Drive wasn’t connected. You can try again any time.');
            },
    );
  }
}
