import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Today's date (at midnight). Shop phones sit on the counter with the app open for
/// days, so "today" can't be read once at start-up: this moves on at midnight, and
/// whenever the app comes back to the screen (a timer may not fire while the phone
/// sleeps, or the clock may have been changed).
final currentDayProvider = NotifierProvider<CurrentDay, DateTime>(CurrentDay.new);

class CurrentDay extends Notifier<DateTime> {
  /// The clock; tests replace it.
  static DateTime Function() clock = DateTime.now;

  Timer? _timer;

  @override
  DateTime build() {
    AppLifecycleListener? lifecycle;
    try {
      lifecycle = AppLifecycleListener(onResume: refresh);
    } catch (_) {
      // No Flutter binding (plain unit tests): midnight timer only.
    }
    ref.onDispose(() {
      _timer?.cancel();
      lifecycle?.dispose();
    });
    final today = _today();
    _scheduleAfter(today);
    return today;
  }

  /// Local time: the shop's day ends at its own midnight, whatever the clock's zone.
  static DateTime _now() => clock().toLocal();

  static DateTime _today() {
    final n = _now();
    return DateTime(n.year, n.month, n.day);
  }

  /// Checks the date again (and moves on if it changed).
  void refresh() {
    final today = _today();
    if (today != state) state = today;
    _scheduleAfter(today);
  }

  void _scheduleAfter(DateTime today) {
    _timer?.cancel();
    final midnight = DateTime(today.year, today.month, today.day + 1);
    // A second late, so the new day has surely begun when it fires.
    _timer = Timer(midnight.difference(_now()) + const Duration(seconds: 1), refresh);
  }
}
