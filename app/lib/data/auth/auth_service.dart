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
  const AuthUser({required this.uid, this.email, this.name});
  final String uid;
  final String? email;
  final String? name;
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

  /// The shop this user belongs to, or null if they haven't set one up.
  /// Works offline once the profile has been read once.
  Future<String?> shopIdFor(AuthUser user);

  /// Creates a shop owned by [user]. Needs internet. Returns the new shopId.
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

  AuthUser? _map(User? u) => u == null ? null : AuthUser(uid: u.uid, email: u.email, name: u.displayName);

  @override
  Stream<AuthUser?> userChanges() => _auth.authStateChanges().map(_map);

  Future<void> _initGoogle() => ensureGoogleSignIn();

  @override
  Future<void> signInWithGoogle() async {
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
    await _guard(() => _auth.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken)));
  }

  @override
  Future<void> signInWithEmail(String email, String password) =>
      _guard(() => _auth.signInWithEmailAndPassword(email: email.trim(), password: password));

  @override
  Future<void> registerWithEmail(String email, String password, String name) => _guard(() async {
        final cred = await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
        if (name.trim().isNotEmpty) await cred.user?.updateDisplayName(name.trim());
      });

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
    final shop = _db.collection('shops').doc();
    final profile = {'name': user.name ?? '', 'email': user.email ?? ''};
    try {
      // Order matters: the security rules let the owner record be created only
      // once the shop document (naming its owner) exists, and counters only once
      // the owner is a member. Awaiting each step requires a connection.
      await shop.set({
        ...ShopSettings(name: name.trim(), phone: phone.trim(), address: address.trim(), ownerName: user.name ?? '').toMap(),
        'ownerUid': user.uid,
        'plan': 'free',
        'createdAt': FieldValue.serverTimestamp(),
      }).timeout(_timeout);
      await shop.collection('members').doc(user.uid).set({
        ...profile,
        'role': 'owner',
        'active': true,
        'joinedAt': FieldValue.serverTimestamp(),
      }).timeout(_timeout);
      final batch = _db.batch()
        ..set(shop.collection('counters').doc('bill'), {'value': 0})
        ..set(shop.collection('counters').doc('rx'), {'value': 0})
        ..set(_db.doc('users/${user.uid}'), {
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
        'weak-password' => 'Choose a stronger password (at least 6 characters).',
        'too-many-requests' => 'Too many attempts. Please wait a minute and try again.',
        'network-request-failed' => 'No internet connection. Please connect and try again.',
        'account-exists-with-different-credential' =>
          'This email is already linked to another sign-in method. Try signing in with Google.',
        _ => 'Sign-in failed ($code). Please try again.',
      };
}
