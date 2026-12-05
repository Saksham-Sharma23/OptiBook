import 'dart:developer' as dev;

import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import 'flavor.dart';

/// Crash and error reports, sent to Firebase Crashlytics (free on the Spark plan) in the
/// flavor's own project, so dev reports never mix with real shops'.
///
/// Privacy: reports carry the error, the stack trace, the phone model and the shop/user
/// ids. Never pass customer names, mobile numbers, eye powers or amounts in [reason] or
/// [log]; name the kind of record instead ("Bill", "Customer").
///
/// Until [start] runs (tests, demo screenshots, web) everything goes to the debug log only.
abstract final class Telemetry {
  static bool _on = false;

  /// Turns on crash collection and catches every uncaught error: Flutter framework
  /// errors and errors from async code. Call once, after Firebase.initializeApp.
  static Future<void> start() async {
    if (kIsWeb) return; // Crashlytics has no web SDK.
    try {
      final c = FirebaseCrashlytics.instance;
      await c.setCrashlyticsCollectionEnabled(true);
      await c.setCustomKey('flavor', Flavor.current.name);
      FlutterError.onError = (details) {
        FlutterError.presentError(details);
        c.recordFlutterFatalError(details);
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        c.recordError(error, stack, fatal: true);
        return true;
      };
      _on = true;
    } catch (e) {
      // Never block start-up over crash reporting.
      dev.log('Crash reporting could not start', error: e, name: 'optibook');
    }
  }

  /// Ties later reports to a signed-in shop, so a shop's support request can be matched
  /// to its errors. Pass nulls on sign-out.
  static void setShop({String? uid, String? shopId}) {
    if (!_on) return;
    final c = FirebaseCrashlytics.instance;
    c.setUserIdentifier(uid ?? '');
    c.setCustomKey('shopId', shopId ?? '');
  }

  /// Something went wrong that the app survived (a refused save, an unreadable record).
  static void error(Object error, StackTrace? stack, {required String reason}) {
    dev.log(reason, error: error, stackTrace: stack, name: 'optibook');
    if (_on) FirebaseCrashlytics.instance.recordError(error, stack, reason: reason);
  }

  /// A breadcrumb shown with the next report.
  static void log(String message) {
    dev.log(message, name: 'optibook');
    if (_on) FirebaseCrashlytics.instance.log(message);
  }
}
