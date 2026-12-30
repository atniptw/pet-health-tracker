import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:pet_health_tracker/app.dart';
import 'package:pet_health_tracker/data/household/account_repository.dart';
import 'package:pet_health_tracker/data/household/household_log.dart';
import 'package:pet_health_tracker/data/household/household_repository.dart';
import 'package:pet_health_tracker/data/household/invite_repository.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/pet.dart';
import 'package:pet_health_tracker/ui/session/session.dart';

import 'fake_camera.dart';
import 'test_app.dart';

/// [MockFirebaseAuth], also telling each new listener who is signed in, as
/// Firebase Auth does.
class _Auth extends MockFirebaseAuth {
  _Auth(MockUser user) : super(mockUser: user);

  @override
  Stream<User?> authStateChanges() => Stream.multi((out) {
    out.add(currentUser);
    final changes = super.authStateChanges().listen(out.add);
    out.onCancel = changes.cancel;
  });
}

/// A phone with [phone]'s records whose app can sign in as [name] (default
/// Sam, `sam`), on a [MockFirebaseAuth] and a [FakeFirebaseFirestore],
/// which is [shared] with other phones if given. [google] stands in for the
/// Google sign-in sheet, which otherwise signs in at once.
class HouseholdApp {
  HouseholdApp(
    this.phone, {
    SignInSheet? google,
    String name = 'Sam',
    FakeFirebaseFirestore? shared,
  }) : firestore = shared ?? FakeFirebaseFirestore(),
       auth = _Auth(MockUser(uid: name.toLowerCase(), displayName: name)) {
    accounts = FirestoreAccountRepository(
      auth,
      firestore,
      google: google ?? signInSheet,
      apple: signInSheet,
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
    invites = FirestoreInviteRepository(auth, firestore, phone.clock);
  }

  final TestApp phone;
  final camera = FakeCamera();
  final FakeFirebaseFirestore firestore;
  final MockFirebaseAuth auth;
  late final AccountRepository accounts;
  late final HouseholdRepository households;
  late final InviteRepository invites;

  /// Completes when a household's log may open.
  Future<void>? mayOpen;

  /// A sign-in sheet that signs in at once.
  Future<UserCredential?> signInSheet() => auth.signInWithCredential(null);

  /// [child] in a [MaterialApp] inside the app's [Session].
  Widget wrap(Widget child) => _session(MaterialApp(home: child));

  /// The whole [App] inside its [Session].
  Widget whole() => _session(App(clock: phone.clock));

  Widget _session(Widget child) => Session(
    phone: LogRepositories(pets: phone.pets, eventTypes: phone.eventTypes, events: phone.events),
    accounts: accounts,
    households: households,
    invites: invites,
    camera: camera.call,
    settings: phone.settings,
    openHousehold: (householdId, uid) async {
      await mayOpen;
      return openHouseholdLog(
        firestore,
        phone.settings,
        phone.clock,
        phone.ids,
        householdId: householdId,
        uid: uid,
      );
    },
    phoneHasRecords: phone.records.any,
    loadFailed: App.loadFailed,
    child: child,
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
