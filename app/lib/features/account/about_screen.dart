import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/flavor.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

final _appVersionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version} (${info.buildNumber})';
});

/// What OptiBook is, where the shop's data lives, and the version.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final version = ref.watch(_appVersionProvider).value ?? '…';
    final flavor = Flavor.current == Flavor.prod ? '' : '  ·  test build';
    Widget icon(IconData i) => Icon(i, color: t.textSecondary);

    return PageScaffold(
      title: 'About us',
      large: false,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: Space.page),
          sliver: SliverList.list(
            children: [
              Center(
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(color: t.accentSoft, borderRadius: BorderRadius.circular(Radii.lg)),
                  child: Icon(Icons.remove_red_eye_rounded, color: t.accent, size: 36),
                ),
              ),
              const SizedBox(height: Space.md),
              Center(child: Text('OptiBook', style: context.text.titleLarge)),
              Center(child: Text('Version $version$flavor', style: context.text.bodySmall)),
              const SizedBox(height: Space.xl),
              Text(
                'OptiBook replaces the paper register at an optical shop. Customers, eye prescriptions, '
                'prescription photos and bills are kept in one place on your phone, and it keeps working '
                'without internet.',
                style: context.text.bodyLarge,
              ),
              const SectionLabel('Your data'),
              Group(
                children: [
                  GroupRow(
                    leading: icon(Icons.lock_outline_rounded),
                    title: 'Only your shop can see it',
                    subtitleLines: 3,
                    subtitle: 'Each shop’s records are kept apart in a secure cloud database in India.',
                  ),
                  GroupRow(
                    leading: icon(Icons.photo_library_outlined),
                    title: 'Photos stay in your Google Drive',
                    subtitleLines: 3,
                    subtitle: 'Prescription photos are saved to the shop owner’s own Drive, not our servers.',
                  ),
                  GroupRow(
                    leading: icon(Icons.bug_report_outlined),
                    title: 'Crash reports, without customer details',
                    subtitleLines: 3,
                    subtitle:
                        'If the app goes wrong it sends the error and phone model, never names, numbers '
                        'or eye powers.',
                  ),
                ],
              ),
              const SectionLabel('More'),
              Group(
                children: [
                  GroupRow(
                    leading: icon(Icons.description_outlined),
                    title: 'Open-source licences',
                    chevron: true,
                    onTap: () =>
                        showLicensePage(context: context, applicationName: 'OptiBook', applicationVersion: version),
                  ),
                ],
              ),
              const SizedBox(height: Space.xl),
              Center(child: Text('Made for optical shops in India', style: context.text.bodySmall)),
            ],
          ),
        ),
      ],
    );
  }
}
