import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/prefs.dart';

const _kHideInRecentsPref = 'hideInRecents';
const _channel = MethodChannel('optibook/window');

/// "Hide in recent apps": blanks OptiBook in the task switcher and blocks screenshots
/// (Android FLAG_SECURE). A device setting, so it survives sign-out. Off by default,
/// because shops often screenshot a bill to send it.
final hideInRecentsProvider = NotifierProvider<HideInRecentsController, bool>(HideInRecentsController.new);

class HideInRecentsController extends Notifier<bool> {
  @override
  bool build() {
    final on = ref.watch(prefsProvider)?.getBool(_kHideInRecentsPref) ?? false;
    _apply(on);
    return on;
  }

  Future<void> set(bool on) async {
    await ref.read(prefsProvider)?.setBool(_kHideInRecentsPref, on);
    await _apply(on);
    state = on;
  }

  static Future<void> _apply(bool on) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('setSecure', {'secure': on});
    } on MissingPluginException {
      // Widget tests: no Android host.
    } on PlatformException {
      // Not fatal; the setting simply has no effect.
    }
  }
}
