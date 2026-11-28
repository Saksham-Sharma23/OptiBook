import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../models/shop.dart';
import '../session.dart';
import 'google.dart';

/// The signed-in person, independent of Firebase types (keeps UI and tests simple).
class AuthUser {
  const AuthUser({required this.uid, this.email, this.name, this.emailVerified = true, this.usesPassword = false});
  final String uid;
  final String? email;
  final String? name;

  /// Google accounts are always verified; email/password accounts after they click the link.
  final bool emailVerified;

  /// Signs in with email and password (not Google): confirming who they are needs the password.
  final bool usesPassword;
}

/// A problem the user should see, already worded for them.
class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Thrown when the user closes the Google account picker. Not an error.
class AuthCancelled implements Exception {
  const AuthCancelled();
}

/// Sign-in and shop onboarding.
abstract class AuthService {
  Stream<AuthUser?> userChanges();
  Future<void> signInWithGoogle();
  Future<void> signInWithEmail(String email, String password);
  Future<void> registerWithEmail(String email, String password, String name);
  Future<void> sendPasswordReset(String email);
  Future<void> signOut();

  /// Emails the signed-in user a link to confirm their address.
  Future<void> sendEmailVerification();

  /// Re-reads the signed-in user (e.g. after they clicked the verification link) and
  /// refreshes their token, so the security rules see the new state. Null if signed out.
  Future<AuthUser?> reloadUser();

  /// Asks the signed-in person to prove it is them again (Google account picker, or
  /// their [password] for email accounts). Firebase requires a recent sign-in before
  /// deleting an account, and we ask before deleting a shop.
  Future<void> confirmIdentity({String? password});

  /// Deletes the signed-in account for good and revokes the app's Google access.
  /// Call [confirmIdentity] first. Signs out.
  Future<void> deleteAccount();

  /// The shop this user belongs to, or null if they haven't set one up.
  /// Works offline once the profile has been read once.
  Future<String?> shopIdFor(AuthUser user);

  /// Creates a shop owned by [user] in one atomic batch: the shop, the owner's
  /// membership, both counters and the users/{uid} profile. Needs internet and a
  /// verified email (the security rules require both). Returns the shopId.
  Future<String> createShop(AuthUser user, {required String name, String phone = '', String address = ''});
}

final authServiceProvider = Provider<AuthService>((ref) => FirebaseAuthService(
      FirebaseAuth.instance,
      ref.watch(firestoreProvider),
    ));

class FirebaseAuthService implements AuthService {
  FirebaseAuthService(this._auth, this._db);
  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  static const _timeout = Duration(seconds: 20);

  AuthUser? _map(User? u) {
    if (u == null) return null;
    final providers = u.providerData.map((p) => p.providerId).toSet();
    return AuthUser(
      uid: u.uid,
      email: u.email,
      name: u.displayName,
      emailVerified: u.emailVerified,
      usesPassword: providers.contains('password') && !providers.contains('google.com'),
    );
  }

  @override
  Stream<AuthUser?> userChanges() => _auth.authStateChanges().map(_map);

  Future<void> _initGoogle() => ensureGoogleSignIn();

  /// Shows the Google account picker and returns a Firebase credential for the choice.
  Future<AuthCredential> _googleCredential() async {
    await _initGoogle();
    final GoogleSignInAccount account;
    try {
      account = await GoogleSignIn.instance.authenticate();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) throw const AuthCancelled();
      throw AuthFailure('Google sign-in did not complete. ${e.description ?? ''}'.trim());
    }
    final idToken = account.authentication.idToken;
    if (idToken == null) throw const AuthFailure('Google did not return a sign-in token. Please try again.');
    return GoogleAuthProvider.credential(idToken: idToken);
  }

  @override
  Future<void> signInWithGoogle() async {
    final credential = await _googleCredential();
    await _guard(() => _auth.signInWithCredential(credential));
  }

  @override
  Future<void> confirmIdentity({String? password}) async {
    final u = _auth.currentUser;
    if (u == null) throw const AuthFailure('You are signed out. Sign in again and retry.');
    final usesPassword = _map(u)!.usesPassword;
    if (usesPassword && (password == null || password.isEmpty)) throw const AuthFailure('Enter your password.');
    final credential = usesPassword
        ? EmailAuthProvider.credential(email: u.email ?? '', password: password!)
        : await _googleCredential();
    try {
      await u.reauthenticateWithCredential(credential);
    } on FirebaseAuthException catch (e) {
      // Picking a different Google account than the one signed in.
      if (e.code == 'user-mismatch') throw const AuthFailure('Choose the Google account this shop belongs to.');
      throw AuthFailure(_message(e.code));
    }
  }

  @override
  Future<void> deleteAccount() async {
    try {
      // Revokes OptiBook's access to the Google account, Drive included.
      await _initGoogle();
      await GoogleSignIn.instance.disconnect();
    } catch (_) {
      // Not a Google account, or already disconnected.
    }
    await _guard(() async => _auth.currentUser?.delete());
    await _auth.signOut();
  }

  @override
  Future<void> signInWithEmail(String email, String password) =>
      _guard(() => _auth.signInWithEmailAndPassword(email: email.trim(), password: password));

  @override
  Future<void> registerWithEmail(String email, String password, String name) => _guard(() async {
        final cred = await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
        if (name.trim().isNotEmpty) await cred.user?.updateDisplayName(name.trim());
        await cred.user?.sendEmailVerification();
      });

  @override
  Future<void> sendEmailVerification() => _guard(() async => _auth.currentUser?.sendEmailVerification());

  @override
  Future<AuthUser?> reloadUser() async {
    final u = _auth.currentUser;
    if (u == null) return null;
    await _guard(() async {
      await u.reload();
      await _auth.currentUser?.getIdToken(true);
    });
    return _map(_auth.currentUser);
  }

  @override
  Future<void> sendPasswordReset(String email) => _guard(() => _auth.sendPasswordResetEmail(email: email.trim()));

  @override
  Future<void> signOut() async {
    try {
      await _initGoogle();
      await GoogleSignIn.instance.signOut();
    } catch (_) {
      // Not signed in with Google, or Google services unavailable: ignore.
    }
    await _auth.signOut();
  }

  @override
  Future<String?> shopIdFor(AuthUser user) async {
    try {
      final d = await _db.doc('users/${user.uid}').get();
      return d.data()?['shopId'] as String?;
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable') {
        throw const AuthFailure('No internet connection. Connect once to finish signing in.');
      }
      rethrow;
    }
  }

  @override
  Future<String> createShop(AuthUser user, {required String name, String phone = '', String address = ''}) async {
    final profileRef = _db.doc('users/${user.uid}');
    try {
      // Confirm we're online (and not already set up) before writing anything: a batch
      // queued offline would complete later and leave the person on the wrong screen.
      final existing = await profileRef.get(const GetOptions(source: Source.server)).timeout(_timeout);
      final already = existing.data()?['shopId'] as String?;
      if (already != null) return already;
      // The rules read email_verified from the ID token, so make sure it is current.
      await _auth.currentUser?.getIdToken(true);

      final shop = _db.collection('shops').doc();
      final profile = {'name': user.name ?? '', 'email': user.email ?? ''};
      final batch = _db.batch()
        ..set(shop, {
          ...ShopSettings(name: name.trim(), phone: phone.trim(), address: address.trim(), ownerName: user.name ?? '').toMap(),
          'ownerUid': user.uid,
          'plan': 'free',
          'createdAt': FieldValue.serverTimestamp(),
        })
        ..set(shop.collection('members').doc(user.uid), {
          ...profile,
          'role': 'owner',
          'active': true,
          'joinedAt': FieldValue.serverTimestamp(),
        })
        ..set(shop.collection('counters').doc('bill'), {'value': 0})
        ..set(shop.collection('counters').doc('rx'), {'value': 0})
        ..set(profileRef, {
          ...profile,
          'shopId': shop.id,
          'role': 'owner',
          'createdAt': FieldValue.serverTimestamp(),
        });
      await batch.commit().timeout(_timeout);
      return shop.id;
    } on TimeoutException {
      throw const AuthFailure('Setting up the shop needs an internet connection. Please connect and try again.');
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable') {
        throw const AuthFailure('Setting up the shop needs an internet connection. Please connect and try again.');
      }
      if (e.code == 'permission-denied') {
        throw const AuthFailure('Please confirm your email address first, then try again.');
      }
      throw AuthFailure('Could not create the shop (${e.code}). Please try again.');
    }
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_message(e.code));
    }
  }

  static String _message(String code) => switch (code) {
        'invalid-email' => 'That email address doesn’t look right.',
        'user-disabled' => 'This account has been disabled. Contact support.',
        'user-not-found' || 'wrong-password' || 'invalid-credential' => 'Email or password is incorrect.',
        'email-already-in-use' => 'An account with this email already exists. Sign in instead.',
        'weak-password' || 'password-does-not-meet-requirements' =>
          'Choose a stronger password: at least 8 characters, with letters and numbers.',
        'too-many-requests' => 'Too many attempts. Please wait a minute and try again.',
        'network-request-failed' => 'No internet connection. Please connect and try again.',
        'requires-recent-login' => 'For your security, please sign in again and retry.',
        'account-exists-with-different-credential' =>
          'This email is already linked to another sign-in method. Try signing in with Google.',
        _ => 'Sign-in failed ($code). Please try again.',
      };
}
