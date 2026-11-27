import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'auth/auth_controller.dart';
import 'photos/photo_sync.dart';
import 'providers.dart';

/// Finishes work saved while offline: permanent bill/Rx numbers and photo uploads.
/// Runs on sign-in, when the app comes back to the foreground, and every 2 minutes.
class BackgroundSync extends ConsumerStatefulWidget {
  const BackgroundSync({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<BackgroundSync> createState() => _BackgroundSyncState();
}

class _BackgroundSyncState extends ConsumerState<BackgroundSync> with WidgetsBindingObserver {
  Timer? _timer;
  bool _running = false;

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
    } catch (_) {
      // Offline or not permitted yet: try again next time.
    } finally {
      _running = false;
    }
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
