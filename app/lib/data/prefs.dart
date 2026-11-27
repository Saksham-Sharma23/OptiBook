import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device preferences. Overridden in main() with the loaded instance.
/// Null in tests: features that need it fall back to in-memory behaviour.
final prefsProvider = Provider<SharedPreferences?>((_) => null);
