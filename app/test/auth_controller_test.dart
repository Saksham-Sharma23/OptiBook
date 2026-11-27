import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/auth/auth_controller.dart';
import 'package:optibook/data/auth/auth_service.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/data/session.dart';

/// In-memory stand-in for Firebase Auth + the users/{uid} profile.
class FakeAuthService implements AuthService {
  final _users = StreamController<AuthUser?>.broadcast();
  final Map<String, String> shopOf = {};
  bool offline = false;
  AuthUser? current;

  void emit(AuthUser? u) {
    current = u;
    _users.add(u);
  }

  @override
  Stream<AuthUser?> userChanges() => _users.stream;

  @override
  Future<void> signInWithGoogle() async => emit(const AuthUser(uid: 'g1', email: 'owner@gmail.com', name: 'Owner'));

  @override
  Future<void> signInWithEmail(String email, String password) async {
    if (password != 'secret1') throw const AuthFailure('Email or password is incorrect.');
    emit(AuthUser(uid: 'e1', email: email));
  }

  @override
  Future<void> registerWithEmail(String email, String password, String name) async =>
      emit(AuthUser(uid: 'e2', email: email, name: name));

  @override
  Future<void> sendPasswordReset(String email) async {}

  @override
  Future<void> signOut() async => emit(null);

  @override
  Future<String?> shopIdFor(AuthUser user) async {
    if (offline) throw const AuthFailure('No internet connection. Connect once to finish signing in.');
    return shopOf[user.uid];
  }

  @override
  Future<String> createShop(AuthUser user, {required String name, String phone = '', String address = ''}) async {
    if (offline) throw const AuthFailure('Setting up the shop needs an internet connection.');
    shopOf[user.uid] = 'shop-${user.uid}';
    return shopOf[user.uid]!;
  }
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  late FakeAuthService fake;
  late ProviderContainer c;

  setUp(() {
    fake = FakeAuthService();
    c = ProviderContainer(overrides: [authServiceProvider.overrideWithValue(fake)]);
    addTearDown(c.dispose);
    c.listen(authControllerProvider, (_, _) {}, fireImmediately: true);
  });

  AuthStage stage() => c.read(authControllerProvider);

  test('starts loading, then signed out when nobody is signed in', () async {
    expect(stage(), isA<AuthLoading>());
    fake.emit(null);
    await settle();
    expect(stage(), isA<SignedOut>());
    expect(c.read(sessionProvider), isNull);
  });

  test('first Google sign-in goes to shop setup, then into the shop', () async {
    fake.emit(null);
    await settle();
    await c.read(authControllerProvider.notifier).signInWithGoogle();
    await settle();
    expect(stage(), isA<NeedsShop>());
    expect(c.read(isDemoProvider), isTrue, reason: 'no shop yet, so still no Firestore session');

    await c.read(authControllerProvider.notifier).createShop(name: 'Drishti Opticals');
    await settle();
    final s = stage();
    expect(s, isA<SignedIn>());
    expect((s as SignedIn).session.shopId, 'shop-g1');
    expect(c.read(sessionProvider), const ShopSession(shopId: 'shop-g1', uid: 'g1'));
    expect(c.read(isDemoProvider), isFalse);
  });

  test('a returning owner goes straight to their shop', () async {
    fake.shopOf['g1'] = 'shopX';
    fake.emit(const AuthUser(uid: 'g1'));
    await settle();
    expect(stage(), isA<SignedIn>());
    expect(c.read(sessionProvider)?.shopId, 'shopX');
  });

  test('wrong password surfaces a friendly message', () async {
    fake.emit(null);
    await settle();
    await expectLater(
      c.read(authControllerProvider.notifier).signInWithEmail('a@b.com', 'nope'),
      throwsA(isA<AuthFailure>().having((e) => e.message, 'message', contains('incorrect'))),
    );
    expect(stage(), isA<SignedOut>());
  });

  test('offline on first sign-in shows an error, then retry succeeds', () async {
    fake.shopOf['g1'] = 'shopY';
    fake.offline = true;
    fake.emit(const AuthUser(uid: 'g1'));
    await settle();
    expect((stage() as SignedOut).error, contains('internet'));

    fake.offline = false;
    await c.read(authControllerProvider.notifier).retry();
    expect(stage(), isA<SignedIn>());
  });

  test('sign out clears the session', () async {
    fake.shopOf['g1'] = 'shopZ';
    fake.emit(const AuthUser(uid: 'g1'));
    await settle();
    expect(c.read(sessionProvider), isNotNull);

    await c.read(authControllerProvider.notifier).signOut();
    await settle();
    expect(stage(), isA<SignedOut>());
    expect(c.read(sessionProvider), isNull);
  });

  test('demo mode uses sample data and leaves back to login', () async {
    fake.emit(null);
    await settle();
    c.read(authControllerProvider.notifier).enterDemo();
    expect(stage(), isA<DemoMode>());
    expect(c.read(isDemoProvider), isTrue);

    await c.read(authControllerProvider.notifier).signOut();
    expect(stage(), isA<SignedOut>());
  });
}
