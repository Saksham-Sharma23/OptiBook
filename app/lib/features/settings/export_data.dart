import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme.dart';
import '../../data/export/shop_export.dart';
import '../../data/photos/photo_cloud.dart';
import '../../data/photos/photo_sync.dart';
import '../../data/providers.dart';
import '../../widgets/common.dart';
import '../../core/telemetry.dart';

const _xlsxMime = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const _jsonMime = 'application/json';

/// Reads every record of the shop. In a signed-in shop this comes from the server,
/// so an export is never missing records the phone hasn't seen (throws offline).
Future<ShopExport> collectExport(WidgetRef ref) async {
  final settings = await ref.read(settingsRepositoryProvider).get();
  final customers = await ref.read(customerRepositoryProvider).all();
  final prescriptions = await ref.read(prescriptionRepositoryProvider).all();
  final bills = await ref.read(billRepositoryProvider).all();
  return ShopExport(
    settings: settings,
    customers: customers,
    prescriptions: prescriptions,
    bills: bills,
    exportedAt: DateTime.now(),
  );
}

/// Asks how to export (share the Excel file, or save it with a full backup to
/// Google Drive) and does it.
Future<void> exportData(BuildContext context, WidgetRef ref) async {
  final demo = ref.read(isDemoProvider);
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) {
      final t = ctx.tokens;
      Widget option(String value, IconData icon, String title, String subtitle) => GroupRow(
        leading: Icon(icon, color: t.textSecondary),
        title: title,
        subtitle: subtitle,
        chevron: true,
        onTap: () => Navigator.pop(ctx, value),
      );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Export data', style: ctx.text.titleLarge),
              const SizedBox(height: Space.xs),
              Text(
                'All customers, prescriptions, bills, items and payments, in an Excel file.',
                style: ctx.text.bodyMedium,
              ),
              const SizedBox(height: Space.lg),
              Group(
                children: [
                  option(
                    'share',
                    Icons.ios_share_rounded,
                    'Share Excel file',
                    'Send by WhatsApp or email, or save to Files',
                  ),
                  if (!demo)
                    option(
                      'drive',
                      Icons.add_to_drive_outlined,
                      'Save to Google Drive',
                      'In OptiBook / Exports, with a full backup file',
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  if (choice == null || !context.mounted) return;

  final navigator = Navigator.of(context, rootNavigator: true);
  var busy = true;
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: Space.lg),
              Expanded(child: Text(choice == 'drive' ? 'Saving to Google Drive…' : 'Preparing the file…')),
            ],
          ),
        ),
      ),
    ),
  );
  void done() {
    if (busy) navigator.pop();
    busy = false;
  }

  try {
    final export = await collectExport(ref);
    final xlsx = export.toXlsx();
    if (choice == 'share') {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/${export.fileStem}.xlsx');
      await file.writeAsBytes(xlsx, flush: true);
      done();
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: _xlsxMime)],
          subject: export.fileStem,
        ),
      );
    } else {
      final cloud = ref.read(photoCloudProvider);
      if (!await cloud.isConnected() && !await cloud.connect()) throw const DriveNotConnected();
      await cloud.uploadFile(xlsx, '${export.fileStem}.xlsx', mimeType: _xlsxMime);
      await cloud.uploadFile(export.toJson(), '${export.fileStem} backup.json', mimeType: _jsonMime);
      done();
      if (context.mounted) {
        toast(context, 'Saved to Google Drive: OptiBook / Exports');
      }
    }
  } catch (e) {
    Telemetry.error(e, null, reason: 'Export failed');
    done();
    if (!context.mounted) return;
    toast(context, switch (e) {
      DriveNotConnected() => 'Google Drive wasn’t connected. Try again and allow access.',
      TimeoutException() || SocketException() => 'Exporting needs an internet connection, so nothing is left out.',
      _ when '$e'.contains('unavailable') => 'Exporting needs an internet connection, so nothing is left out.',
      _ => 'Could not export. Please try again.',
    });
  }
}
