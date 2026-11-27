import 'package:google_sign_in/google_sign_in.dart';

import '../../core/config.dart';

Future<void>? _init;

/// GoogleSignIn may be initialised only once per app run; login and Drive share this.
Future<void> ensureGoogleSignIn() =>
    _init ??= GoogleSignIn.instance.initialize(serverClientId: AppConfig.googleServerClientId);
