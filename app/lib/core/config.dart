import 'package:flutter/foundation.dart' show kIsWeb;

import 'flavor.dart';

/// Build-time configuration. Per-environment values live in [Flavor].
class AppConfig {
  AppConfig._();

  /// OAuth "web" client Google sign-in needs to issue an ID token Firebase accepts.
  /// Null on Android: the plugin reads `default_web_client_id` from the flavor's
  /// google-services.json, so dev and prod each use their own project's client.
  static String? get googleServerClientId => kIsWeb ? Flavor.current.googleWebClientId : null;

  /// reCAPTCHA v3 site key for App Check on the web build (`--dart-define=RECAPTCHA_SITE_KEY=...`).
  /// Empty means App Check is not activated on web.
  static const recaptchaSiteKey = String.fromEnvironment('RECAPTCHA_SITE_KEY');

  /// How Android builds prove to App Check that they are genuine OptiBook.
  /// `debug` (default): a registered debug token, for APKs shared directly (not via
  /// Google Play). `play`: Play Integrity, once the app is published on Google Play.
  static const appCheckMode = String.fromEnvironment('APP_CHECK', defaultValue: 'debug');

  /// The debug token registered in the console (App Check → Manage debug tokens).
  /// Passed with `--dart-define-from-file=app_check.<flavor>.json` (git-ignored); see app/SETUP.md.
  /// Empty: the SDK makes a random one per install and prints it to logcat.
  static const appCheckDebugToken = String.fromEnvironment('APP_CHECK_DEBUG_TOKEN');

  /// Lock again after the app has been in the background this long.
  static const appLockTimeout = Duration(minutes: 1);

  /// Email/password accounts: at least this many characters, with a letter and a digit.
  /// Mirrors the password policy set in the Firebase console (see app/SETUP.md).
  static const minPasswordLength = 8;
}
