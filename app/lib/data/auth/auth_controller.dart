import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../session.dart';
import 'auth_service.dart';

/// Where the person is in the sign-in journey. Drives routing.
sealed class AuthStage {
  const AuthStage();
}

/// Checking for a saved sign-in (app start).
class AuthLoading extends AuthStage {
  const AuthLoading();
}

/// Nobody signed in: show the login screen.
class SignedOut extends AuthStage {
  const SignedOut({this.error});
  final String? error;
}

/// Signed in, but no shop yet: show shop setup.
class NeedsShop extends AuthStage {
  const NeedsShop(this.user);
  final AuthUser user;
}

/// Signed in to a shop: the app runs on Firestore.
class SignedIn extends AuthStage {
  const SignedIn(this.user, this.session);
  final AuthUser user;
  final ShopSession session;
}

/// Exploring with sample data, no account.
class DemoMode extends AuthStage {
  const DemoMode();
}

final authControllerProvider = NotifierProvider<AuthController, AuthStage>(AuthController.new);

class AuthController extends Notifier<AuthStage> {
  StreamSubscription<AuthUser?>? _sub;
  AuthUser? _lastUser;

  AuthService get _auth => ref.read(authServiceProvider);

  @override
  AuthStage build() {
    _sub = ref.watch(authServiceProvider).userChanges().listen(_onUser);
    ref.onDispose(() => _sub?.cancel());
    return const AuthLoading();
  }

  Future<void> _onUser(AuthUser? user) async {
    _lastUser = user;
    if (state is DemoMode && user == null) return;
    if (user == null) {
      _setSession(null);
      state = const SignedOut();
      return;
    }
    await _resolve(user);
  }

  Future<void> _resolve(AuthUser user) async {
    try {
      final shopId = await _auth.shopIdFor(user);
      if (_lastUser?.uid != user.uid) return; // signed out meanwhile
      if (shopId == null) {
        _setSession(null);
        state = NeedsShop(user);
      } else {
        final session = ShopSession(shopId: shopId, uid: user.uid);
        _setSession(session);
        state = SignedIn(user, session);
      }
    } catch (e) {
      _setSession(null);
      state = SignedOut(error: e is AuthFailure ? e.message : 'Could not load your shop. Please try again.');
    }
  }

  void _setSession(ShopSession? s) {
    final n = ref.read(sessionProvider.notifier);
    s == null ? n.signOut() : n.signIn(s);
  }

  // --- Actions (errors surface as AuthFailure for the UI) ---

  /// Returns false if the user closed the Google picker.
  Future<bool> signInWithGoogle() async {
    try {
      await _auth.signInWithGoogle();
      return true;
    } on AuthCancelled {
      return false;
    }
  }

  Future<void> signInWithEmail(String email, String password) => _auth.signInWithEmail(email, password);

  Future<void> registerWithEmail(String email, String password, String name) =>
      _auth.registerWithEmail(email, password, name);

  Future<void> sendPasswordReset(String email) => _auth.sendPasswordReset(email);

  Future<void> createShop({required String name, String phone = '', String address = ''}) async {
    final s = state;
    if (s is! NeedsShop) return;
    await _auth.createShop(s.user, name: name, phone: phone, address: address);
    await _resolve(s.user);
  }

  Future<void> signOut() async {
    if (state is DemoMode) {
      state = const SignedOut();
      return;
    }
    await _auth.signOut();
  }

  /// Retry after a failure (e.g. offline at first launch).
  Future<void> retry() async {
    final u = _lastUser;
    if (u == null) return;
    state = const AuthLoading();
    await _resolve(u);
  }

  void enterDemo() {
    _setSession(null);
    state = const DemoMode();
  }
}
