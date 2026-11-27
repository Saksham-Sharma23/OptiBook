import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/router.dart';
import 'core/theme.dart';
import 'data/background_sync.dart';
import 'data/prefs.dart';
import 'features/lock/app_lock.dart';
import 'features/settings/settings_screen.dart' show themeModeProvider;
import 'firebase_options_dev.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Dev project (optibook-4fe9f). A prod flavor with its own options is added at go-live.
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // Keep a full offline copy on the device: the app works without internet and
  // syncs when back online. One shop's data is small, so no cache size limit.
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
  );
  final prefs = await SharedPreferences.getInstance();
  runApp(ProviderScope(
    overrides: [prefsProvider.overrideWithValue(prefs)],
    child: const OptiBookApp(),
  ));
}

class OptiBookApp extends ConsumerWidget {
  const OptiBookApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'OptiBook',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ref.watch(themeModeProvider),
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) => AppLockGate(child: BackgroundSync(child: child ?? const SizedBox.shrink())),
    );
  }
}
