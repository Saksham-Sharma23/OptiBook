// L1: the Light / Dark / Automatic choice must survive closing the app.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:optibook/data/prefs.dart';
import 'package:optibook/features/settings/settings_screen.dart' show themeModeProvider;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<ProviderContainer> openApp() async {
    final prefs = await SharedPreferences.getInstance();
    return ProviderContainer(overrides: [prefsProvider.overrideWithValue(prefs)]);
  }

  test('starts on Automatic', () async {
    SharedPreferences.setMockInitialValues({});
    final app = await openApp();
    expect(app.read(themeModeProvider), ThemeMode.system);
  });

  test('the chosen theme is still chosen after a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final first = await openApp();
    await first.read(themeModeProvider.notifier).set(ThemeMode.light);
    first.dispose();

    final again = await openApp();
    expect(again.read(themeModeProvider), ThemeMode.light);
    await again.read(themeModeProvider.notifier).set(ThemeMode.dark);
    again.dispose();

    expect((await openApp()).read(themeModeProvider), ThemeMode.dark);
  });

  test('an unknown saved value falls back to Automatic', () async {
    SharedPreferences.setMockInitialValues({'themeMode': 'sepia'});
    expect((await openApp()).read(themeModeProvider), ThemeMode.system);
  });
}
