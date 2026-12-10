import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clarity.dart';
import '../../core/motion.dart';
import '../../data/prefs.dart';
import '../../data/providers.dart' show settingsProvider;

const _kLockKey = 'appLockEnabled';
const _kLockMinutesKey = 'appLockMinutes';

/// The choices for how long the app may be away before it asks again.
const kAppLockMinutes = [1, 5, 15];

class AppLockState {
  const AppLockState({required this.enabled, required this.locked, this.covered = false, this.minutes = 1});
  final bool enabled;
  final bool locked;

  /// Off screen with the lock on: the lock screen is drawn over the app, so neither the
  /// app switcher nor the moment of coming back shows customer records. Lifted on return
  /// if the app was away for less than [minutes].
  final bool covered;
  final int minutes;

  /// Whether the lock screen is drawn.
  bool get shown => locked || covered;

  AppLockState copyWith({bool? enabled, bool? locked, bool? covered, int? minutes}) => AppLockState(
    enabled: enabled ?? this.enabled,
    locked: locked ?? this.locked,
    covered: covered ?? this.covered,
    minutes: minutes ?? this.minutes,
  );
}

final appLockProvider = NotifierProvider<AppLockController, AppLockState>(AppLockController.new);

/// PIN / fingerprint lock using the phone's own screen lock (no separate PIN to remember).
class AppLockController extends Notifier<AppLockState> {
  final _auth = LocalAuthentication();
  DateTime? _backgroundedAt;
  bool _prompting = false;

  @override
  AppLockState build() {
    final prefs = ref.watch(prefsProvider);
    final enabled = prefs?.getBool(_kLockKey) ?? false;
    final minutes = prefs?.getInt(_kLockMinutesKey);
    return AppLockState(
      enabled: enabled,
      locked: enabled,
      minutes: kAppLockMinutes.contains(minutes) ? minutes! : kAppLockMinutes.first,
    );
  }

  Future<void> setMinutes(int minutes) async {
    if (!kAppLockMinutes.contains(minutes)) return;
    await ref.read(prefsProvider)?.setInt(_kLockMinutesKey, minutes);
    state = state.copyWith(minutes: minutes);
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
    state = state.copyWith(enabled: on, locked: false, covered: false);
    return true;
  }

  Future<void> unlock() async {
    if (await _authenticate('Unlock OptiBook')) {
      Motion.confirm();
      state = state.copyWith(locked: false, covered: false);
    }
  }

  /// The app has left the screen (another app, home, or the screen turned off).
  void onHidden() {
    _backgroundedAt ??= DateTime.now();
    if (state.enabled && !state.covered) state = state.copyWith(covered: true);
  }

  void onResumed() {
    final since = _backgroundedAt;
    _backgroundedAt = null;
    // The phone's own PIN screen (while unlocking) also takes the app off screen: not "away".
    final away = !_prompting && since != null && DateTime.now().difference(since) >= Duration(minutes: state.minutes);
    if (state.covered || (state.enabled && away)) {
      state = state.copyWith(locked: state.locked || (state.enabled && away), covered: false);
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

/// Wraps the whole app; covers it with the lock screen when locked or off screen.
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
    if (s == AppLifecycleState.hidden || s == AppLifecycleState.paused) lock.onHidden();
    if (s == AppLifecycleState.resumed) {
      lock.onResumed();
      if (ref.read(appLockProvider).locked) lock.unlock();
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = ref.watch(appLockProvider.select((l) => l.shown));
    return Stack(
      children: [
        // Keep the app alive underneath, but hidden and unreachable.
        ExcludeSemantics(
          excluding: shown,
          child: IgnorePointer(ignoring: shown, child: widget.child),
        ),
        // No fade either way: fading in would show the records for a moment, and fading
        // out would flash dark every time the shop comes back from WhatsApp.
        if (shown) const _LockScreen(),
      ],
    );
  }
}

/// Shown over the app while it is locked: always dark, the shop's name, and a
/// big fingerprint button. The phone's own prompt also offers its PIN.
class _LockScreen extends ConsumerWidget {
  const _LockScreen();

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
