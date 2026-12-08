import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../device_data.dart';
import '../prefs.dart';
import '../photos/photo_sync.dart';
import '../session.dart';
import '../shop_eraser.dart';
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

/// Signed in with an email address that isn't confirmed yet, and no shop: ask them to
/// click the link we emailed. The security rules only let verified accounts create a shop.
class NeedsVerification extends AuthStage {
  const NeedsVerification(this.user);
  final AuthUser user;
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

  /// The sign-out wipe in progress, if any. A new sign-in waits for it, so the
  /// wipe can't stop the new session's listeners.
  Future<void>? _wiping;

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
      _forgetShop();
      state = const SignedOut();
      // Signed out (by us, another device or an expired account): nothing of the
      // shop may stay on this phone. Also runs at a signed-out start, to catch a wipe
      // that was interrupted.
      _wiping = _wipeDevice();
      await _wiping;
      return;
    }
    await _resolve(user);
  }

  Future<void> _wipeDevice() async {
    try {
      await ref.read(deviceDataProvider).wipe();
    } catch (_) {
      // Best effort; DeviceData already logs.
    }
    // Drop in-memory copies of the old shop's photo state.
    ref.invalidate(photoSyncProvider);
    ref.invalidate(photoCloudProvider);
    ref.invalidate(drivePhotoFileProvider);
  }

  Future<void> _resolve(AuthUser user) async {
    try {
      await _wiping;
      if (_lastUser?.uid != user.uid) return; // signed out meanwhile
      // Opened before on this phone: go straight in, and confirm with the server
      // in the background (a restart no longer waits for the network).
      final remembered = _rememberedShop(user.uid);
      if (remembered != null) {
        _enterShop(user, remembered);
        unawaited(_confirmShop(user, remembered));
        return;
      }
      final shopId = await _auth.shopIdFor(user);
      if (_lastUser?.uid != user.uid) return; // signed out meanwhile
      _apply(user, shopId);
    } catch (e) {
      _setSession(null);
      state = SignedOut(error: e is AuthFailure ? e.message : 'Could not load your shop. Please try again.');
    }
  }

  /// Checks the remembered shop with the server. Offline or a passing error keeps
  /// it; a different answer (shop deleted or moved on another phone) is followed.
  Future<void> _confirmShop(AuthUser user, String remembered) async {
    final String? shopId;
    try {
      shopId = await _auth.shopIdFor(user);
    } catch (_) {
      return;
    }
    if (_lastUser?.uid != user.uid || shopId == remembered) return;
    _apply(user, shopId);
  }

  /// Moves to the stage for [shopId] (null: no shop yet).
  void _apply(AuthUser user, String? shopId) {
    if (shopId == null) {
      _forgetShop();
      _setSession(null);
      state = user.emailVerified ? NeedsShop(user) : NeedsVerification(user);
    } else {
      _enterShop(user, shopId);
    }
  }

  void _enterShop(AuthUser user, String shopId) {
    _rememberShop(user.uid, shopId);
    final session = ShopSession(shopId: shopId, uid: user.uid);
    _setSession(session);
    state = SignedIn(user, session);
  }

  String? _rememberedShop(String uid) {
    final saved = ref.read(prefsProvider)?.getString(kCachedShopPref);
    if (saved == null) return null;
    final parts = saved.split('|');
    return parts.length == 2 && parts[0] == uid && parts[1].isNotEmpty ? parts[1] : null;
  }

  void _rememberShop(String uid, String shopId) {
    final prefs = ref.read(prefsProvider);
    final value = '$uid|$shopId';
    if (prefs != null && prefs.getString(kCachedShopPref) != value) unawaited(prefs.setString(kCachedShopPref, value));
  }

  void _forgetShop() => unawaited(ref.read(prefsProvider)?.remove(kCachedShopPref) ?? Future<void>.value());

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

  Future<void> resendVerification() => _auth.sendEmailVerification();

  /// After the user clicked the link: returns false if the address still isn't confirmed.
  Future<bool> checkVerification() async {
    final u = await _auth.reloadUser();
    if (u == null || !u.emailVerified) return false;
    _lastUser = u;
    await _resolve(u);
    return true;
  }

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

  /// "Delete my shop": confirms it is the owner, deletes every record of the shop,
  /// then the account itself. The phone is wiped as on sign-out.
  ///
  /// Throws [AuthCancelled] if the Google picker is closed, [AuthFailure] for a wrong
  /// password or when offline. If deleting stops halfway, calling again finishes it.
  Future<void> deleteShopAndAccount({String? password, void Function(String step)? onProgress}) async {
    final s = state;
    if (s is! SignedIn) return;
    await _auth.confirmIdentity(password: password);
    try {
      await ref.read(shopEraserProvider(s.session)).eraseAll(onProgress: onProgress);
    } on EraseOffline {
      throw const AuthFailure('Deleting the shop needs an internet connection. Connect and try again.');
    }
    onProgress?.call('account');
    await _auth.deleteAccount();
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
