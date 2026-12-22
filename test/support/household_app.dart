import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:pet_health_tracker/app.dart';
import 'package:pet_health_tracker/data/household/account_repository.dart';
import 'package:pet_health_tracker/data/household/household_log.dart';
import 'package:pet_health_tracker/data/household/household_repository.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/pet.dart';
import 'package:pet_health_tracker/ui/session/session.dart';

import 'test_app.dart';

/// A phone with [phone]'s records whose app can sign in as Sam (`sam`), on a
/// [FakeFirebaseFirestore] and a [MockFirebaseAuth].
class HouseholdApp {
  HouseholdApp(this.phone) {
    accounts = FirestoreAccountRepository(
      auth,
      firestore,
      google: () => auth.signInWithCredential(null),
      apple: () => auth.signInWithCredential(null),
      signOutOfGoogle: () async {},
      clearCache: () async {},
    );
    households = FirestoreHouseholdRepository(
      auth,
      firestore,
      phone.records,
      phone.settings,
      phone.ids,
    );
  }

  final TestApp phone;
  final firestore = FakeFirebaseFirestore();
  final auth = MockFirebaseAuth(
    mockUser: MockUser(uid: 'sam', displayName: 'Sam'),
  );
  late final AccountRepository accounts;
  late final HouseholdRepository households;

  /// [child] in a [MaterialApp] inside the app's [Session].
  Widget wrap(Widget child) => Session(
    phone: LogRepositories(pets: phone.pets, eventTypes: phone.eventTypes, events: phone.events),
    accounts: accounts,
    households: households,
    settings: phone.settings,
    openHousehold: (householdId, uid) => openHouseholdLog(
      firestore,
      phone.settings,
      phone.clock,
      phone.ids,
      householdId: householdId,
      uid: uid,
    ),
    loadFailed: App.loadFailed,
    child: MaterialApp(home: child),
  );

  /// Adds the household [id], owned by Sam, holding a dog named [petName],
  /// and lists it in Sam's `people` document.
  Future<void> addHousehold(String id, {required String name, required String petName}) async {
    await firestore.doc('households/$id').set({'name': name, 'ownerId': 'sam'});
    await firestore.doc('households/$id/members/sam').set({'role': 'owner'});
    await firestore.doc('households/$id/names/sam').set({'displayName': 'Sam'});
    final log = await openHouseholdLog(
      firestore,
      phone.settings,
      phone.clock,
      phone.ids,
      householdId: id,
      uid: 'sam',
    );
    await log.pets.add(name: petName, species: Species.dog);
    final person = firestore.doc('people/sam');
    final listed = (await person.get()).data()?['households'] as List? ?? const [];
    await person.set({
      'displayName': 'Sam',
      'households': [...listed, id],
    });
  }
}
