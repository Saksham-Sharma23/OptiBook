import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/flavor.dart';
import '../../core/secure_window.dart';
import '../../data/auth/auth_controller.dart';
import '../../data/photos/photo_sync.dart';
import '../../data/prefs.dart';
import '../../data/providers.dart';
import '../../data/test_data.dart';
import '../account/about_screen.dart' show packageInfoProvider;
import '../lock/app_lock.dart';
import '../../widgets/clarity_page.dart';
import '../../widgets/common.dart' show confirm, runWithProgress, toast;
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
    final c = Clarity.of(context);
    final shop = ref.watch(settingsProvider).value;
    final counts = ref.watch(recordCountsProvider).value;
    String n(int? v) => counts == null ? '…' : (v == null ? 'Offline' : '$v');
    final demo = ref.watch(isDemoProvider);
    final mode = ref.watch(themeModeProvider);
    final stage = ref.watch(authControllerProvider);
    final lock = ref.watch(appLockProvider);
    final signedIn = stage is SignedIn;
    final version = ref.watch(packageInfoProvider).value?.version;
    const white = Colors.white;

    return ClarityPage(
      title: 'Settings',
      children: [
        const SizedBox(height: 12),
        ClarityGroup(
          indent: 70,
          children: [
            ClarityRow(
              leading: const IconTile(
                icon: Icon(Icons.storefront_outlined, color: white, size: 22),
                color: Color(0xFF111114),
              ),
              title: shop?.name ?? '',
              titleWeight: FontWeight.w600,
              subtitle: 'Name, phone, address and what bills say',
              chevron: true,
              onTap: () => context.push('/settings/shop'),
            ),
            ClarityRow(
              leading: const SizedBox(width: 40),
              title: 'Bill and Rx numbers',
              value: '${shop?.billPrefix ?? 'INV'}-0001 · ${shop?.rxPrefix ?? 'RX'}-0001',
              chevron: true,
              onTap: () => context.push('/settings/shop'),
            ),
          ],
        ),
        const ClaritySectionLabel('Appearance', top: 22),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(CRadius.card)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClaritySegmented<ThemeMode>(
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
                padding: const EdgeInsets.fromLTRB(2, 14, 0, 8),
                child: Text('Bottom bar', style: inter(14, c.secondary, weight: FontWeight.w500)),
              ),
              ClaritySegmented<NavBarStyle>(
                values: NavBarStyle.values,
                selected: ref.watch(navBarStyleProvider),
                label: (s) => s.label,
                onChanged: (s) => ref.read(navBarStyleProvider.notifier).set(s),
              ),
            ],
          ),
        ),
        if (signedIn) ...[
          const ClaritySectionLabel('Photo backup', top: 22),
          const ClarityGroup(children: [_DriveRow()]),
        ],
        const ClaritySectionLabel('Privacy', top: 22),
        ClarityGroup(
          children: [
            ClaritySwitchRow(
              title: 'App lock',
              subtitle: lock.minutes == 1
                  ? 'Fingerprint or phone PIN after 1 minute away'
                  : 'Fingerprint or phone PIN after ${lock.minutes} minutes away',
              value: lock.enabled,
              onChanged: (on) async {
                final ok = await ref.read(appLockProvider.notifier).setEnabled(on);
                if (!ok && on && context.mounted) {
                  toast(context, 'Set up a screen lock or fingerprint on this phone first.');
                }
              },
            ),
            if (lock.enabled)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Ask again after', style: inter(14, c.secondary, weight: FontWeight.w500)),
                    const SizedBox(height: 8),
                    ClaritySegmented<int>(
                      values: kAppLockMinutes,
                      selected: lock.minutes,
                      label: (m) => '$m min',
                      onChanged: (m) => ref.read(appLockProvider.notifier).setMinutes(m),
                    ),
                  ],
                ),
              ),
            ClaritySwitchRow(
              title: 'Hide in recent apps',
              subtitle: 'Also blocks screenshots',
              value: ref.watch(hideInRecentsProvider),
              onChanged: (on) => ref.read(hideInRecentsProvider.notifier).set(on),
            ),
          ],
        ),
        const ClaritySectionLabel('Tools', top: 22),
        ClarityGroup(
          children: [
            ClarityRow(
              title: 'Customer messages',
              subtitle: 'How “order ready” and payment reminders sound on WhatsApp',
              chevron: true,
              onTap: () => context.push('/settings/messages'),
            ),
            ClarityRow(
              title: 'Power calculator',
              subtitle: 'Transposition and reading power',
              chevron: true,
              onTap: () => context.push('/calculator'),
            ),
          ],
        ),
        const ClaritySectionLabel('Your data', top: 22),
        ClarityGroup(
          children: [
            ClarityRow(title: 'Customers', value: n(counts?.customers)),
            ClarityRow(title: 'Prescriptions', value: n(counts?.prescriptions)),
            ClarityRow(title: 'Bills', value: n(counts?.bills)),
          ],
        ),
        const SizedBox(height: 12),
        ClarityGroup(
          children: [
            ClarityRow(
              title: 'Export to Excel',
              subtitle: 'Every customer, prescription and bill',
              chevron: true,
              onTap: () => exportData(context, ref),
            ),
            ClarityRow(
              title: 'Trash',
              subtitle: 'Deleted records, kept for 30 days',
              chevron: true,
              onTap: () => context.push('/settings/trash'),
            ),
            if (signedIn)
              ClarityRow(
                title: 'Delete shop',
                titleColor: c.due,
                titleWeight: FontWeight.w500,
                onTap: () => context.push('/settings/delete-shop'),
              ),
          ],
        ),
        if (!demo && Flavor.current == Flavor.dev) ...[
          const ClaritySectionLabel('Testing (dev app only)', top: 22),
          ClarityGroup(
            children: [
              ClarityRow(
                title: 'Fill with test data',
                subtitle: 'About 30 customers, 45 prescriptions and 35 bills in every state',
                onTap: () => _fillTestData(context, ref),
              ),
              ClarityRow(
                title: 'Remove test data',
                subtitle: 'Moves the test customers and their records to Trash',
                onTap: () => _removeTestData(context, ref),
              ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        if (demo)
          const ClarityNotice(
            text:
                'Demo mode. Sample data kept on this phone only; it resets when the app restarts. '
                'Sign in to save your shop’s data to the cloud.',
          )
        else
          ClarityFootnote(
            '${version == null ? '' : 'OptiBook $version · '}Saved to the cloud and available offline. '
            'Changes sync automatically when online.',
            center: true,
          ),
      ],
    );
  }
}

/// Google Drive connection and upload status.
class _DriveRow extends ConsumerWidget {
  const _DriveRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    final sync = ref.watch(photoSyncProvider);
    String photos(int n) => '$n photo${n == 1 ? '' : 's'}';
    final waiting = [
      if (sync.pending > 0) '${photos(sync.pending)} waiting',
      if (sync.failed > 0) '${photos(sync.failed)} couldn’t upload, tap to try again',
      if (sync.pending == 0 && sync.failed == 0) 'All photos backed up',
    ].join(' · ');
    final connected = sync.connected == true;
    return ClarityRow(
      leading: IconTile(
        icon: Icon(connected ? Icons.cloud_done_outlined : Icons.cloud_outlined, color: Colors.white, size: 21),
        color: connected ? c.paid : const Color(0xFF6B6B73),
        size: 36,
      ),
      title: 'Google Drive',
      subtitle: sync.busy
          ? 'Uploading…'
          : connected
          ? (sync.lastError ?? (sync.failed > 0 ? waiting : '$waiting · OptiBook/Prescriptions'))
          : 'Connect to back up prescription photos${sync.pending + sync.failed > 0 ? ' · $waiting' : ''}',
      trailing: connected ? null : Text('Connect', style: inter(15, c.accentText, weight: FontWeight.w600)),
      onTap: connected
          ? () => ref.read(photoSyncProvider.notifier).retryFailed()
          : () async {
              final ok = await ref.read(photoSyncProvider.notifier).connect();
              if (ok || !context.mounted) return;
              final problem = ref.read(photoCloudProvider).connectProblem;
              toast(
                context,
                problem == null
                    ? 'Google Drive wasn’t connected. You can try again any time.'
                    : 'Google Drive couldn’t connect ($problem). Please try again, or tell your app support.',
              );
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
