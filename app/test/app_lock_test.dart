// M3: the app lock covers the records the moment the app leaves the screen, and the
// shop chooses how long it may be away before it asks again.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/prefs.dart';
import 'package:optibook/features/lock/app_lock.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<ProviderContainer> openApp(Map<String, Object> saved) async {
    SharedPreferences.setMockInitialValues(saved);
    final prefs = await SharedPreferences.getInstance();
    return ProviderContainer(overrides: [prefsProvider.overrideWithValue(prefs)]);
  }

  test('asks again after 1 minute unless the shop chose otherwise', () async {
    final app = await openApp({});
    expect(app.read(appLockProvider).minutes, 1);
    expect(app.read(appLockProvider).shown, isFalse, reason: 'the lock is off');
  });

  test('the chosen wait is kept after a restart; odd saved values fall back to 1', () async {
    final first = await openApp({'appLockEnabled': true});
    await first.read(appLockProvider.notifier).setMinutes(15);
    first.dispose();

    final prefs = await SharedPreferences.getInstance();
    final again = ProviderContainer(overrides: [prefsProvider.overrideWithValue(prefs)]);
    expect(again.read(appLockProvider).minutes, 15);
    await again.read(appLockProvider.notifier).setMinutes(7);
    expect(again.read(appLockProvider).minutes, 15, reason: 'only 1, 5 or 15');

    final odd = await openApp({'appLockMinutes': 7});
    expect(odd.read(appLockProvider).minutes, 1);
  });

  test('leaving the screen covers the app at once; coming back soon lifts the cover', () async {
    final app = await openApp({'appLockEnabled': true, 'appLockMinutes': 5});
    final lock = app.read(appLockProvider.notifier);
    expect(app.read(appLockProvider).locked, isTrue, reason: 'a cold start asks first');

    lock.onHidden();
    expect(app.read(appLockProvider).covered, isTrue);
    expect(app.read(appLockProvider).shown, isTrue);

    lock.onResumed();
    expect(app.read(appLockProvider).covered, isFalse);
    expect(app.read(appLockProvider).locked, isTrue, reason: 'still locked from the cold start');
  });

  test('nothing is covered while the lock is off', () async {
    final app = await openApp({});
    app.read(appLockProvider.notifier).onHidden();
    expect(app.read(appLockProvider).shown, isFalse);
  });
}
