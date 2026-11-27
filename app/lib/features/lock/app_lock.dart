import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/prefs.dart';

const _kLockKey = 'appLockEnabled';

class AppLockState {
  const AppLockState({required this.enabled, required this.locked});
  final bool enabled;
  final bool locked;
}

final appLockProvider = NotifierProvider<AppLockController, AppLockState>(AppLockController.new);

/// PIN / fingerprint lock using the phone's own screen lock (no separate PIN to remember).
class AppLockController extends Notifier<AppLockState> {
  final _auth = LocalAuthentication();
  DateTime? _backgroundedAt;
  bool _prompting = false;

  @override
  AppLockState build() {
    final enabled = ref.watch(prefsProvider)?.getBool(_kLockKey) ?? false;
    return AppLockState(enabled: enabled, locked: enabled);
  }

  Future<bool> deviceSupportsLock() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// Turns the lock on after confirming the user can unlock; returns success.
  Future<bool> setEnabled(bool on) async {
    if (on) {
      if (!await deviceSupportsLock()) return false;
      if (!await _authenticate('Confirm to turn on app lock')) return false;
    }
    await ref.read(prefsProvider)?.setBool(_kLockKey, on);
    state = AppLockState(enabled: on, locked: false);
    return true;
  }

  Future<void> unlock() async {
    if (await _authenticate('Unlock OptiBook')) {
      Motion.confirm();
      state = AppLockState(enabled: state.enabled, locked: false);
    }
  }

  void onPaused() => _backgroundedAt = DateTime.now();

  void onResumed() {
    final since = _backgroundedAt;
    _backgroundedAt = null;
    if (state.enabled && !_prompting && since != null && DateTime.now().difference(since) >= AppConfig.appLockTimeout) {
      state = AppLockState(enabled: true, locked: true);
    }
  }

  Future<bool> _authenticate(String reason) async {
    if (_prompting) return false;
    _prompting = true;
    try {
      // Allows fingerprint/face or the phone's PIN/pattern as fallback.
      return await _auth.authenticate(localizedReason: reason, persistAcrossBackgrounding: true);
    } catch (_) {
      return false;
    } finally {
      _prompting = false;
    }
  }
}

/// Wraps the whole app; covers it with the lock screen when locked.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Ask straight away on a cold start when the lock is on.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(appLockProvider).locked) ref.read(appLockProvider.notifier).unlock();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    final lock = ref.read(appLockProvider.notifier);
    if (s == AppLifecycleState.paused) lock.onPaused();
    if (s == AppLifecycleState.resumed) {
      lock.onResumed();
      if (ref.read(appLockProvider).locked) lock.unlock();
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = ref.watch(appLockProvider).locked;
    return Stack(
      children: [
        // Keep the app alive underneath, but hidden and unreachable.
        ExcludeSemantics(excluding: locked, child: IgnorePointer(ignoring: locked, child: widget.child)),
        AnimatedSwitcher(
          duration: Motion.medium,
          child: locked ? const _LockScreen(key: ValueKey('lock')) : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _LockScreen extends ConsumerWidget {
  const _LockScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    return Material(
      color: t.bg,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(Space.xxl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(color: t.accentSoft, shape: BoxShape.circle),
                  child: Icon(Icons.lock_outline_rounded, color: t.accent, size: 30),
                ),
                const SizedBox(height: Space.xl),
                Text('OptiBook is locked', style: context.text.titleLarge),
                const SizedBox(height: Space.sm),
                Text('Use your fingerprint or phone PIN to continue.',
                    textAlign: TextAlign.center, style: context.text.bodyMedium),
                const SizedBox(height: Space.xl),
                FilledButton.icon(
                  onPressed: () => ref.read(appLockProvider.notifier).unlock(),
                  icon: const Icon(Icons.fingerprint_rounded),
                  label: const Text('Unlock'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
