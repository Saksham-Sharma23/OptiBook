import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/config.dart';
import '../../core/motion.dart';
import '../../data/prefs.dart';
import '../../data/providers.dart' show settingsProvider;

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
        ExcludeSemantics(
          excluding: locked,
          child: IgnorePointer(ignoring: locked, child: widget.child),
        ),
        AnimatedSwitcher(
          duration: Motion.medium,
          child: locked ? const _LockScreen(key: ValueKey('lock')) : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

/// Shown over the app while it is locked: always dark, the shop's name, and a
/// big fingerprint button. The phone's own prompt also offers its PIN.
class _LockScreen extends ConsumerWidget {
  const _LockScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shop = ref.watch(settingsProvider).value?.name;
    void unlock() => ref.read(appLockProvider.notifier).unlock();
    const ink = Color(0xFF111114);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Material(
        color: ink,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 28, 40),
            child: Column(
              children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const OptiBookMark(width: 120),
                      const SizedBox(height: 24),
                      Text(
                        shop == null || shop.isEmpty ? 'OptiBook is locked' : shop,
                        textAlign: TextAlign.center,
                        style: inter(26, Colors.white, weight: FontWeight.w600, spacing: -0.6),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Locked to keep customer records private',
                        textAlign: TextAlign.center,
                        style: inter(16, const Color(0xFFA6A6AE)),
                      ),
                    ],
                  ),
                ),
                Semantics(
                  button: true,
                  label: 'Unlock with fingerprint',
                  excludeSemantics: true,
                  child: Material(
                    color: Colors.white.withValues(alpha: 0.10),
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: unlock,
                      child: const SizedBox(
                        width: 88,
                        height: 88,
                        child: Icon(Icons.fingerprint_rounded, size: 46, color: Colors.white),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text('Touch to unlock', style: inter(16, Colors.white, weight: FontWeight.w500)),
                const SizedBox(height: 14),
                TextButton(
                  onPressed: unlock,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF9DB7FF),
                    minimumSize: const Size(0, 44),
                    textStyle: inter(16, const Color(0xFF9DB7FF), weight: FontWeight.w500),
                  ),
                  child: const Text('Use phone PIN'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
