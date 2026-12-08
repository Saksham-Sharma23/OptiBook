import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/flavor.dart';
import '../../core/secure_window.dart';
import '../../core/theme.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/photos/photo_sync.dart';
import '../../data/prefs.dart';
import '../../data/providers.dart';
import '../../data/test_data.dart';
import '../lock/app_lock.dart';
import '../../widgets/common.dart';
import '../../widgets/nav_surface.dart';
import 'export_data.dart';

const _kThemeModePref = 'themeMode';

/// App-wide theme choice (Automatic follows the phone's dark mode). Saved on the phone,
/// so it survives restarts; a device setting, so it also survives sign-out.
final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final saved = ref.watch(prefsProvider)?.getString(_kThemeModePref);
    return ThemeMode.values.firstWhere((m) => m.name == saved, orElse: () => ThemeMode.system);
  }

  Future<void> set(ThemeMode m) async {
    state = m;
    await ref.read(prefsProvider)?.setString(_kThemeModePref, m.name);
  }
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
              const SectionLabel('Shop', top: 0),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.xs, Space.lg, 0, Space.sm),
                child: Text('Bottom bar', style: context.text.titleSmall),
              ),
              Segmented<NavBarStyle>(
                values: NavBarStyle.values,
                selected: ref.watch(navBarStyleProvider),
                label: (s) => s.label,
                onChanged: (s) => ref.read(navBarStyleProvider.notifier).set(s),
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
              if (!demo && Flavor.current == Flavor.dev) ...[
                const SectionLabel('Testing (dev app only)'),
                Group(
                  children: [
                    GroupRow(
                      leading: icon(Icons.science_outlined),
                      title: 'Fill with test data',
                      subtitle: 'About 30 customers, 45 prescriptions and 35 bills in every state',
                      subtitleLines: 2,
                      onTap: () => _fillTestData(context, ref),
                    ),
                    GroupRow(
                      leading: icon(Icons.cleaning_services_outlined),
                      title: 'Remove test data',
                      subtitle: 'Moves the test customers and their records to Trash',
                      subtitleLines: 2,
                      onTap: () => _removeTestData(context, ref),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: Space.md),
              demo
                  ? const Note(
                      icon: Icons.info_outline_rounded,
                      tone: 'warning',
                      text:
                          'Demo mode. Sample data kept on this phone only; it resets when the app restarts. '
                          'Sign in to save your shop’s data to the cloud.',
                    )
                  : const Note(
                      icon: Icons.cloud_done_outlined,
                      text: 'Saved to the cloud and available offline. Changes sync automatically when online.',
                    ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Google Drive connection and upload status.
class _DriveRow extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final sync = ref.watch(photoSyncProvider);
    final waiting = sync.pending == 0
        ? 'All photos backed up'
        : '${sync.pending} photo${sync.pending == 1 ? '' : 's'} waiting';
    final connected = sync.connected == true;
    return GroupRow(
      leading: Icon(
        connected ? Icons.cloud_done_outlined : Icons.cloud_outlined,
        color: connected ? t.success : t.textSecondary,
      ),
      title: 'Google Drive',
      subtitle: sync.busy
          ? 'Uploading…'
          : connected
          ? '$waiting · OptiBook/Prescriptions'
          : 'Connect to back up prescription photos${sync.pending > 0 ? ' · $waiting' : ''}',
      trailing: connected ? null : Text('Connect', style: context.text.labelMedium?.copyWith(color: t.accent)),
      onTap: connected
          ? () => ref.read(photoSyncProvider.notifier).run()
          : () async {
              final ok = await ref.read(photoSyncProvider.notifier).connect();
              if (!ok && context.mounted) toast(context, 'Google Drive wasn’t connected. You can try again any time.');
            },
    );
  }
}

Future<void> _fillTestData(BuildContext context, WidgetRef ref) async {
  final ok = await confirm(
    context,
    title: 'Fill with test data?',
    message:
        'Adds about 30 customers, 45 prescriptions and 35 bills to this shop, with dates from today back '
        'to two years ago. Their mobile numbers start with 5, so they can’t reach a real person. '
        'Needs internet; it takes about a minute.',
    action: 'Add test data',
  );
  if (!ok || !context.mounted) return;
  TestDataCounts? added;
  final done = await runWithProgress(context, 'Adding test records… this takes about a minute', () async {
    added = await fillTestData(
      customers: ref.read(customerRepositoryProvider),
      prescriptions: ref.read(prescriptionRepositoryProvider),
      bills: ref.read(billRepositoryProvider),
    );
  });
  if (done && added != null && context.mounted) {
    toast(
      context,
      'Added ${added!.customers} customers, ${added!.prescriptions} prescriptions and ${added!.bills} bills',
    );
  }
}

Future<void> _removeTestData(BuildContext context, WidgetRef ref) async {
  final ok = await confirm(
    context,
    title: 'Remove test data?',
    message:
        'Moves every test customer, with their prescriptions and bills, to the Trash. '
        'Empty the Trash afterwards to delete them for good. Needs internet.',
    action: 'Remove',
  );
  if (!ok || !context.mounted) return;
  var removed = 0;
  final done = await runWithProgress(context, 'Removing test records…', () async {
    removed = await removeTestData(ref.read(customerRepositoryProvider));
  });
  if (done && context.mounted) toast(context, 'Moved $removed test customers and their records to Trash');
}
