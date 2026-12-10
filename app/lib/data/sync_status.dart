import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'session.dart';

/// A change the server refused. Firestore has already undone it on this phone.
class WriteFailure {
  const WriteFailure(this.what, this.error);

  /// What was being saved, worded to start a sentence: "Bill INV-0042", "Moving to Trash".
  final String what;
  final Object error;

  /// One sentence for a snackbar.
  ///
  /// "The cloud refused it" means the security rules said no. If it happens on prod but not
  /// dev, the prod rules are usually older than the app: see "Troubleshooting" in SETUP.md.
  String get message {
    final code = error is FirebaseException ? (error as FirebaseException).code : '';
    return switch (code) {
      'permission-denied' || 'invalid-argument' =>
        '$what wasn’t saved: the cloud refused it, so it was undone on this phone. Please check it and try again.',
      'resource-exhausted' => '$what wasn’t saved: today’s free limit is used up. Please try again later today.',
      _ => '$what wasn’t saved${code.isEmpty ? '' : ' ($code)'}. Please try again.',
    };
  }
}

/// Every Firestore write the app makes goes through [track] (see `_fireAndForget`
/// in firestore_repositories.dart). A write's future completes only once the server
/// has confirmed it, so the number in flight is the number "waiting for internet".
///
/// A plain singleton because repositories aren't Riverpod-aware; [syncStatusProvider]
/// exposes it to the UI.
class WriteTracker {
  WriteTracker._();
  static final instance = WriteTracker._();

  final _pending = StreamController<int>.broadcast();
  final _failures = StreamController<WriteFailure>.broadcast();
  int _count = 0;

  /// Bumped by [reset], so writes from before a sign-out can't change the count.
  int _generation = 0;

  int get pending => _count;
  Stream<int> get pendingChanges => _pending.stream;
  Stream<WriteFailure> get failures => _failures.stream;

  void track(Future<void> write, String what) {
    final generation = _generation;
    _set(_count + 1);
    write
        .then<void>(
          (_) {},
          onError: (Object e) {
            if (generation == _generation) _failures.add(WriteFailure(what, e));
          },
        )
        .whenComplete(() {
          if (generation == _generation) _set(_count - 1);
        });
  }

  /// After sign-out wiped the offline copy, its unsent writes are gone too.
  void reset() {
    _generation++;
    _set(0);
  }

  void _set(int n) {
    _count = n < 0 ? 0 : n;
    _pending.add(_count);
  }
}

/// What the sync chip shows.
class SyncStatus {
  const SyncStatus({this.pending = 0, this.fromEarlier = false});

  /// Changes made since the app opened that the server hasn't confirmed yet.
  final int pending;

  /// Changes from an earlier session still queued on this phone (count unknown).
  final bool fromEarlier;

  bool get waiting => pending > 0 || fromEarlier;

  String get label => pending > 0 ? '$pending waiting' : 'Waiting';

  String get explanation => pending > 0
      ? '$pending change${pending == 1 ? ' is' : 's are'} saved on this phone and will reach the cloud when the '
            'internet is back. Don’t sign out or uninstall the app until then.'
      : 'Some changes from earlier are saved on this phone and will reach the cloud when the internet is back. '
            'Don’t sign out or uninstall the app until then.';
}

final syncStatusProvider = NotifierProvider<SyncStatusController, SyncStatus>(SyncStatusController.new);

class SyncStatusController extends Notifier<SyncStatus> {
  @override
  SyncStatus build() {
    final tracker = WriteTracker.instance;
    final sub = tracker.pendingChanges.listen((n) => state = SyncStatus(pending: n, fromEarlier: state.fromEarlier));
    ref.onDispose(sub.cancel);
    // Writes queued in an earlier session (offline, then the app was closed) aren't
    // in the tracker, so ask Firestore once per sign-in whether any are left.
    if (ref.watch(sessionProvider) != null) _checkEarlier();
    return SyncStatus(pending: tracker.pending);
  }

  Future<void> _checkEarlier() async {
    late final Future<void> wait;
    try {
      wait = ref.read(firestoreProvider).waitForPendingWrites();
      await wait.timeout(const Duration(seconds: 5));
      return; // Nothing left over.
    } on TimeoutException {
      state = SyncStatus(pending: state.pending, fromEarlier: true);
    } catch (_) {
      return; // Signed out meanwhile, or no Firestore (tests).
    }
    try {
      await wait;
    } catch (_) {
      // Signed out meanwhile; the wipe resets the status.
    }
    state = SyncStatus(pending: state.pending);
  }
}
