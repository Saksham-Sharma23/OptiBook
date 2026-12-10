import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/config.dart';
import 'core/flavor.dart';
import 'core/router.dart';
import 'core/secure_window.dart';
import 'core/telemetry.dart';
import 'core/theme.dart';
import 'data/background_sync.dart';
import 'data/prefs.dart';
import 'features/lock/app_lock.dart';
import 'features/settings/settings_screen.dart' show themeModeProvider;
import 'widgets/common.dart' show WriteFailureListener;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // dev → optibook-4fe9f, prod → optibook-prod (chosen by --flavor; see core/flavor.dart).
  await Firebase.initializeApp(options: Flavor.current.firebaseOptions);
  // Keep a full offline copy on the device: the app works without internet and
  // syncs when back online. It is wiped on sign-out (see DeviceData.wipe).
  // Set before anything touches Firestore.
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
  );
  // Independent start-up steps run side by side instead of one after another:
  // crash reports, App Check and the phone's preferences.
  final (_, _, prefs) = await (Telemetry.start(), _activateAppCheck(), SharedPreferences.getInstance()).wait;
  runApp(ProviderScope(
    overrides: [prefsProvider.overrideWithValue(prefs)],
    child: const OptiBookApp(),
  ));
}

/// App Check proves requests come from the genuine OptiBook app, so a script holding the
/// public API key is refused once enforcement is switched on in the console.
/// The app is shared as an APK (not on Google Play), so it uses a registered debug token;
/// build with `--dart-define=APP_CHECK=play` to use Play Integrity after publishing.
Future<void> _activateAppCheck() async {
  if (kIsWeb && AppConfig.recaptchaSiteKey.isEmpty) return;
  final token = AppConfig.appCheckDebugToken;
  try {
    await FirebaseAppCheck.instance.activate(
      providerAndroid: AppConfig.appCheckMode == 'play'
          ? const AndroidPlayIntegrityProvider()
          : AndroidDebugProvider(debugToken: token.isEmpty ? null : token),
      providerWeb: kIsWeb ? ReCaptchaV3Provider(AppConfig.recaptchaSiteKey) : null,
    );
  } catch (e) {
    // Never block start-up; until enforcement is on, requests still succeed without a token.
    Telemetry.error(e, null, reason: 'App Check could not start');
  }
}

/// App-wide snackbars that aren't tied to one screen (e.g. a change the cloud refused).
final rootMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// The app's language: English as written in India.
const kAppLocale = Locale('en', 'IN');

class OptiBookApp extends ConsumerWidget {
  const OptiBookApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(hideInRecentsProvider); // applies the saved "hide in recent apps" choice
    return MaterialApp.router(
      scaffoldMessengerKey: rootMessengerKey,
      title: 'OptiBook',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ref.watch(themeModeProvider),
      // Indian English: date pickers type and show dates day first (DD/MM/YYYY),
      // like the date of birth field and the shops' own habit.
      locale: kAppLocale,
      supportedLocales: const [kAppLocale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => WriteFailureListener(
        messengerKey: rootMessengerKey,
        child: AppLockGate(child: BackgroundSync(child: child ?? const SizedBox.shrink())),
      ),
    );
  }
}
