import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:optibook/data/auth/auth_controller.dart';
import 'package:optibook/data/auth/auth_service.dart';
import 'package:optibook/data/device_data.dart';
import 'package:optibook/data/prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:optibook/data/providers.dart';
import 'package:optibook/data/session.dart';

/// In-memory stand-in for Firebase Auth + the users/{uid} profile.
class FakeAuthService implements AuthService {
  int identityChecks = 0;
  bool deleted = false;

  @override
  Future<void> confirmIdentity({String? password}) async {
    identityChecks++;
    if (current?.usesPassword == true && password != 'secret-123') throw const AuthFailure('Email or password is incorrect.');
  }

  @override
  Future<void> deleteAccount() async {
    deleted = true;
    await signOut();
  }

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
      emit(AuthUser(uid: 'e2', email: email, name: name, emailVerified: false));

  int verificationEmails = 0;
  bool verifiedOnReload = false;

  @override
  Future<void> sendEmailVerification() async => verificationEmails++;

  @override
  Future<AuthUser?> reloadUser() async {
    final u = current;
    if (u == null) return null;
    return current = AuthUser(uid: u.uid, email: u.email, name: u.name, emailVerified: verifiedOnReload);
  }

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

/// Records wipes instead of touching Firestore and the file system.
class FakeDeviceData implements DeviceData {
  int wipes = 0;
  bool synced = true;

  @override
  Future<bool> allSynced({Duration timeout = const Duration(seconds: 4)}) async => synced;

  @override
  Future<void> wipe() async => wipes++;
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  late FakeAuthService fake;
  late FakeDeviceData device;
  late ProviderContainer c;

  setUp(() {
    fake = FakeAuthService();
    device = FakeDeviceData();
    c = ProviderContainer(overrides: [
      authServiceProvider.overrideWithValue(fake),
      deviceDataProvider.overrideWithValue(device),
    ]);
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

  test('sign out clears the session and wipes the shop from this phone', () async {
    fake.shopOf['g1'] = 'shopZ';
    fake.emit(const AuthUser(uid: 'g1'));
    await settle();
    expect(c.read(sessionProvider), isNotNull);
    expect(device.wipes, 0);

    await c.read(authControllerProvider.notifier).signOut();
    await settle();
    expect(stage(), isA<SignedOut>());
    expect(c.read(sessionProvider), isNull);
    expect(device.wipes, 1);
  });

  test('a new email account must confirm its address before shop setup', () async {
    fake.emit(null);
    await settle();
    await c.read(authControllerProvider.notifier).registerWithEmail('new@shop.in', 'secret12', 'Neha');
    await settle();
    expect(stage(), isA<NeedsVerification>());

    await c.read(authControllerProvider.notifier).resendVerification();
    expect(fake.verificationEmails, 1);

    expect(await c.read(authControllerProvider.notifier).checkVerification(), isFalse);
    expect(stage(), isA<NeedsVerification>());

    fake.verifiedOnReload = true;
    expect(await c.read(authControllerProvider.notifier).checkVerification(), isTrue);
    expect(stage(), isA<NeedsShop>());
  });

  test('an unverified account that already belongs to a shop goes straight in', () async {
    fake.shopOf['e9'] = 'shopE';
    fake.emit(const AuthUser(uid: 'e9', emailVerified: false));
    await settle();
    expect(stage(), isA<SignedIn>());
  });

  group('remembered shop (instant start)', () {
    late SharedPreferences prefs;
    late ProviderContainer c2;

    Future<void> start({Map<String, Object> saved = const {}}) async {
      SharedPreferences.setMockInitialValues(saved);
      prefs = await SharedPreferences.getInstance();
      c2 = ProviderContainer(overrides: [
        authServiceProvider.overrideWithValue(fake),
        deviceDataProvider.overrideWithValue(device),
        prefsProvider.overrideWithValue(prefs),
      ]);
      addTearDown(c2.dispose);
      c2.listen(authControllerProvider, (_, _) {}, fireImmediately: true);
    }

    AuthStage stage2() => c2.read(authControllerProvider);

    test('the first sign-in asks the server, then remembers the shop', () async {
      await start();
      fake.shopOf['g1'] = 'shopX';
      fake.emit(const AuthUser(uid: 'g1'));
      await settle();
      expect(stage2(), isA<SignedIn>());
      expect(prefs.getString(kCachedShopPref), 'g1|shopX');
    });

    test('a restart opens the remembered shop even when the server can’t be reached', () async {
      await start(saved: {kCachedShopPref: 'g1|shopX'});
      fake.offline = true;
      fake.emit(const AuthUser(uid: 'g1'));
      await settle();
      expect(stage2(), isA<SignedIn>());
      expect(c2.read(sessionProvider)?.shopId, 'shopX');
    });

    test('a shop remembered for another account is not used', () async {
      await start(saved: {kCachedShopPref: 'someoneElse|shopQ'});
      fake.shopOf['g1'] = 'shopX';
      fake.emit(const AuthUser(uid: 'g1'));
      await settle();
      expect(c2.read(sessionProvider)?.shopId, 'shopX');
    });

    test('the server’s answer wins when it differs (shop deleted on another phone)', () async {
      await start(saved: {kCachedShopPref: 'g1|gone'});
      fake.emit(const AuthUser(uid: 'g1')); // no shop for g1 on the server any more
      await settle();
      expect(stage2(), isA<NeedsShop>());
      expect(c2.read(sessionProvider), isNull);
      expect(prefs.getString(kCachedShopPref), isNull);
    });

    test('signing out forgets the shop', () async {
      await start(saved: {kCachedShopPref: 'g1|shopX'});
      fake.shopOf['g1'] = 'shopX';
      fake.emit(const AuthUser(uid: 'g1'));
      await settle();
      await c2.read(authControllerProvider.notifier).signOut();
      await settle();
      expect(stage2(), isA<SignedOut>());
      expect(prefs.getString(kCachedShopPref), isNull);
    });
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
