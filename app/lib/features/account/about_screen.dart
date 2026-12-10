import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/clarity.dart';
import '../../core/flavor.dart';
import '../../widgets/clarity_page.dart';

/// The app's version, as About and the side menu show it.
final packageInfoProvider = FutureProvider<PackageInfo>((ref) => PackageInfo.fromPlatform());

/// What OptiBook is, where the shop's data lives, and the version.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = Clarity.of(context);
    final info = ref.watch(packageInfoProvider).value;
    final version = info == null ? '…' : '${info.version} (${info.buildNumber})';
    final flavor = Flavor.current == Flavor.prod ? '' : ' · test build';

    Widget point(String title, String text) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: inter(16, c.ink, weight: FontWeight.w500)),
          const SizedBox(height: 2),
          Text(text, style: inter(14, c.secondary, height: 1.4)),
        ],
      ),
    );

    return ClarityPage(
      children: [
        const SizedBox(height: 12),
        const Center(child: AppMarkTile(size: 80)),
        const SizedBox(height: 16),
        Text(
          'OptiBook',
          textAlign: TextAlign.center,
          style: inter(26, c.ink, weight: FontWeight.w700, spacing: -0.7),
        ),
        const SizedBox(height: 3),
        Text('Version $version$flavor', textAlign: TextAlign.center, style: inter(14, c.secondary)),
        const SizedBox(height: 14),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Text(
              'OptiBook replaces the paper register at an optical shop. Customers, eye prescriptions, '
              'prescription photos and bills are kept in one place on your phone, and it keeps working '
              'without internet.',
              textAlign: TextAlign.center,
              style: inter(16, c.ink.withValues(alpha: 0.82), height: 1.5),
            ),
          ),
        ),
        const ClaritySectionLabel('Your data'),
        ClarityGroup(
          children: [
            point(
              'Only your shop can see it',
              'Each shop’s records are kept apart in a secure cloud database in India.',
            ),
            point(
              'Photos stay in your Google Drive',
              'Prescription photos are saved to the shop owner’s own Drive, not our servers.',
            ),
            point(
              'Crash reports, without customer details',
              'If the app goes wrong it sends the error and phone model, never names, numbers or eye powers.',
            ),
          ],
        ),
        const SizedBox(height: 20),
        ClarityGroup(
          children: [
            ClarityRow(
              title: 'Open-source licences',
              chevron: true,
              onTap: () => showLicensePage(context: context, applicationName: 'OptiBook', applicationVersion: version),
            ),
          ],
        ),
        const SizedBox(height: 18),
        const ClarityFootnote('Made for optical shops in India', center: true),
      ],
    );
  }
}
