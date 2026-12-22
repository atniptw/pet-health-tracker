// The doubles below stand in for Firestore classes cloud_firestore marks
// @sealed, as fake_cloud_firestore's own do.
// ignore_for_file: subtype_of_sealed_class

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/household/household_log.dart';

import '../../support/test_app.dart';

typedef _Data = Map<String, dynamic>;

/// [FakeFirebaseFirestore] whose collections can only be read from the
/// phone's cache, as while offline.
class _Offline extends FakeFirebaseFirestore {
  @override
  CollectionReference<_Data> collection(String collectionPath) =>
      _CachedCollection(super.collection(collectionPath));
}

class _CachedCollection extends Fake implements CollectionReference<_Data> {
  _CachedCollection(this._collection);

  final CollectionReference<_Data> _collection;

  @override
  Future<QuerySnapshot<_Data>> get([GetOptions? options]) => options?.source == Source.cache
      ? _collection.get()
      : Future.error(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));
}

void main() {
  test('opens from what the phone already has, without the network', () async {
    final app = await openTestApp();
    final firestore = _Offline();
    await firestore.doc('households/h1/eventTypes/c_1').set({
      'name': 'Ear shaking',
      'matchKey': 'ear shaking',
      'removed': false,
    });

    final log = await openHouseholdLog(
      firestore,
      app.settings,
      app.clock,
      app.ids,
      householdId: 'h1',
      uid: 'sam',
    );

    expect(log.eventTypes.match('ear shaking')?.name, 'Ear shaking');
  });
}
