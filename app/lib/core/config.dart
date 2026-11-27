/// Build-time configuration for the dev project (optibook-4fe9f).
/// A prod flavor gets its own values at go-live (phase B8).
class AppConfig {
  AppConfig._();

  /// OAuth "web" client (client_type 3 in google-services.json). Google sign-in
  /// on Android needs it to issue an ID token that Firebase accepts.
  static const googleServerClientId = '534704218359-u9s40kccm2q23m01bv70hicrpkudq4l9.apps.googleusercontent.com';

  /// Lock again after the app has been in the background this long.
  static const appLockTimeout = Duration(minutes: 1);
}
