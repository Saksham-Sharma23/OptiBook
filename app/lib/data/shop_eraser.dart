import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'session.dart';

/// Thrown when deleting the shop can't reach the server.
class EraseOffline implements Exception {
  const EraseOffline();
}

/// The shop's data collections, deleted before the shop itself.
const kShopCollections = ['bills', 'prescriptions', 'customers', 'trash', 'invites'];

final shopEraserProvider = Provider.family<ShopEraser, ShopSession>(
  (ref, session) => ShopEraser(ref.watch(firestoreProvider), session),
);

/// Deletes a whole shop from Firestore: every record, the Trash, invites, staff,
/// the counters, the shop and the owner's profile ("Delete my shop").
///
/// Every step waits for the server, so it needs internet. If it stops halfway,
/// run it again: the shop and the owner's membership go last, so the owner keeps
/// access to whatever is left.
class ShopEraser {
  ShopEraser(this._db, this._session, {this.timeout = const Duration(seconds: 30)});
  final FirebaseFirestore _db;
  final ShopSession _session;
  final Duration timeout;

  static const _pageSize = 400;

  DocumentReference<Map<String, dynamic>> get _shop => _db.collection('shops').doc(_session.shopId);

  Future<T> _online<T>(Future<T> f) async {
    try {
      return await f.timeout(timeout);
    } on TimeoutException {
      throw const EraseOffline();
    } on FirebaseException catch (e) {
      if (e.code == 'unavailable') throw const EraseOffline();
      rethrow;
    }
  }

  Future<QuerySnapshot<Map<String, dynamic>>> _page(Query<Map<String, dynamic>> q) =>
      _online(q.limit(_pageSize).get(const GetOptions(source: Source.server)));

  /// [onProgress] gets a short description of each step, for the UI.
  Future<void> eraseAll({void Function(String step)? onProgress}) async {
    // Fail early, before deleting anything, when the server can't be reached.
    await _online(_shop.get(const GetOptions(source: Source.server)));

    for (final name in kShopCollections) {
      onProgress?.call(name);
      while (true) {
        final page = await _page(_shop.collection(name));
        if (page.docs.isEmpty) break;
        final batch = _db.batch();
        for (final d in page.docs) {
          batch.delete(d.reference);
        }
        await _online(batch.commit());
      }
    }

    onProgress?.call('members');
    final others = (await _page(_shop.collection('members'))).docs.where((d) => d.id != _session.uid).toList();
    if (others.isNotEmpty) {
      final batch = _db.batch();
      for (final d in others) {
        batch.delete(d.reference);
      }
      await _online(batch.commit());
    }

    // Last, together: the rules allow deleting the counters and the owner's own
    // membership only in the batch that deletes the shop.
    onProgress?.call('shop');
    final last = _db.batch()
      ..delete(_shop.collection('counters').doc('bill'))
      ..delete(_shop.collection('counters').doc('rx'))
      ..delete(_shop.collection('members').doc(_session.uid))
      ..delete(_shop)
      ..delete(_db.doc('users/${_session.uid}'));
    await _online(last.commit());
  }
}
