import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'auth/auth_controller.dart';
import 'photos/photo_sync.dart';
import 'providers.dart';
import 'repositories/repositories.dart' show kUpgradeBatch;

/// Finishes work saved while offline: permanent bill/Rx numbers and photo uploads.
/// Runs on sign-in, when the app comes back to the foreground, and every 2 minutes.
/// Once per session it also adds search keywords to records saved by older
/// versions and removes what has been in the Trash for more than 30 days.
class BackgroundSync extends ConsumerStatefulWidget {
  const BackgroundSync({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<BackgroundSync> createState() => _BackgroundSyncState();
}

class _BackgroundSyncState extends ConsumerState<BackgroundSync> with WidgetsBindingObserver {
  Timer? _timer;
  bool _running = false;

  /// Housekeeping done for this shop session (keywords upgrade, Trash cleanup).
  Object? _tidied;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(minutes: 2), (_) => _sync());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync();
  }

  Future<void> _sync() async {
    if (_running || ref.read(authControllerProvider) is! SignedIn) return;
    _running = true;
    try {
      await ref.read(billRepositoryProvider).finalizePendingNumbers();
      await ref.read(prescriptionRepositoryProvider).finalizePendingNumbers();
      await ref.read(photoSyncProvider.notifier).run();
      await _tidy();
    } catch (_) {
      // Offline or not permitted yet: try again next time.
    } finally {
      _running = false;
    }
  }

  Future<void> _tidy() async {
    final session = (ref.read(authControllerProvider) as SignedIn).session;
    if (_tidied == session) return;
    for (final upgrade in [
      ref.read(customerRepositoryProvider).upgradeOldRecords,
      ref.read(prescriptionRepositoryProvider).upgradeOldRecords,
      ref.read(billRepositoryProvider).upgradeOldRecords,
    ]) {
      await upgradeAll(upgrade);
    }
    await ref.read(trashRepositoryProvider).purgeExpired();
    _tidied = session;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authControllerProvider, (prev, next) {
      if (next is SignedIn && prev is! SignedIn) {
        ref.read(photoSyncProvider.notifier).refreshConnection();
        _sync();
      }
    });
    return widget.child;
  }
}

/// Runs [upgrade] (one call finds up to [kUpgradeBatch] old records and sends their
/// upgrade) until a call finds less than a full page: those were the last. A shop with
/// thousands of old records takes a few calls, at most 20. Asking again after a partial
/// page would only find the same records while their upgrade is on its way (or after the
/// cloud refused it), reading them again for nothing.
Future<void> upgradeAll(Future<int> Function() upgrade) async {
  for (var i = 0; i < 20; i++) {
    if (await upgrade() < kUpgradeBatch) return;
  }
}
