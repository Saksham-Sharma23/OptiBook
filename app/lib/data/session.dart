import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

  void signIn(ShopSession session) => state = session;
  void signOut() => state = null;
}

/// Overridden in tests with a fake Firestore.
final firestoreProvider = Provider<FirebaseFirestore>((_) => FirebaseFirestore.instance);
