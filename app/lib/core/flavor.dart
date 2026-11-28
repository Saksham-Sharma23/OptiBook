import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/services.dart' show appFlavor;

import '../firebase_options_dev.dart' as dev_options;
import '../firebase_options_prod.dart' as prod_options;

/// Which backend this build talks to. Android picks it with `--flavor dev|prod`;
/// web (which has no flavors) with `--dart-define=FLAVOR=prod`. Defaults to dev, so
/// a build can never reach real shops' data by accident.
enum Flavor {
  dev,
  prod;

  static final Flavor current = _detect();

  static Flavor _detect() {
    const defined = String.fromEnvironment('FLAVOR');
    final name = defined.isNotEmpty ? defined : (appFlavor ?? 'dev');
    return name == 'prod' ? Flavor.prod : Flavor.dev;
  }

  bool get isProd => this == Flavor.prod;

  FirebaseOptions get firebaseOptions => switch (this) {
        Flavor.dev => dev_options.DefaultFirebaseOptions.currentPlatform,
        Flavor.prod => prod_options.DefaultFirebaseOptions.currentPlatform,
      };

  /// OAuth "web" client (client_type 3) for Google sign-in on the web build. Android
  /// reads it from the flavor's google-services.json instead.
  String? get googleWebClientId => switch (this) {
        Flavor.dev => '534704218359-u9s40kccm2q23m01bv70hicrpkudq4l9.apps.googleusercontent.com',
        Flavor.prod => '304535893746-06i5lqosti562urdg1m24dbkvlcgrmds.apps.googleusercontent.com',
      };
}
