import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/telemetry.dart';

/// The signed-in shop. Null means "no shop yet": the app runs on demo data.
/// Set by the login flow (phase B2).
class ShopSession {
  const ShopSession({required this.shopId, required this.uid});
  final String shopId;
  final String uid;

  @override
  bool operator ==(Object other) => other is ShopSession && other.shopId == shopId && other.uid == uid;

  @override
  int get hashCode => Object.hash(shopId, uid);
}

final sessionProvider = NotifierProvider<SessionNotifier, ShopSession?>(SessionNotifier.new);

class SessionNotifier extends Notifier<ShopSession?> {
  @override
  ShopSession? build() => null;

  // Crash reports name the shop (ids only), so a support request can be matched to them.
  void signIn(ShopSession session) {
    state = session;
    Telemetry.setShop(uid: session.uid, shopId: session.shopId);
  }

  void signOut() {
    state = null;
    Telemetry.setShop();
  }
}

/// Phone preference remembering the signed-in account's shop ("uid|shopId"), so a
/// restart opens the shop at once instead of waiting for the server. Cleared on sign-out.
const kCachedShopPref = 'cachedShop';

/// Overridden in tests with a fake Firestore.
final firestoreProvider = Provider<FirebaseFirestore>((_) => FirebaseFirestore.instance);
