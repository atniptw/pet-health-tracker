import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../domain/person.dart';
import '../report_failure.dart';
import '../repositories.dart';
import 'paths.dart';

/// Shows a provider's sign-in sheet and signs in to Firebase with it;
/// null when the person closed the sheet. Passed in, since the sheets only
/// run on a phone (research §14).
typedef SignInSheet = Future<UserCredential?> Function();

/// [AccountRepository] on Firebase Auth and the person's `people/{uid}`
/// document. Signing in and renaming wait for the server.
class FirestoreAccountRepository implements AccountRepository {
  FirestoreAccountRepository(
    this._auth,
    this._firestore, {
    required this._google,
    required this._apple,
    required this._signOutOfGoogle,
    required this._clearCache,
  });

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final SignInSheet _google;
  final SignInSheet _apple;
  final Future<void> Function() _signOutOfGoogle;

  /// Terminates Firestore and clears its cache on the phone (research §12).
  final Future<void> Function() _clearCache;

  /// The signed-in person as `people/{uid}` changes; null while signed out
  /// or before their document exists.
  @override
  Stream<Person?> watchPerson() => Stream.multi((out) {
    StreamSubscription<Person?>? person;
    final users = _auth.authStateChanges().listen((user) {
      unawaited(person?.cancel());
      person = null;
      if (user == null) return out.add(null);
      person = _person(user.uid)
          .snapshots()
          .map((doc) => doc.exists ? _fromDoc(doc) : null)
          .listen(out.add, onError: out.addError);
    }, onError: out.addError);
    out.onCancel = () async {
      await users.cancel();
      await person?.cancel();
    };
  });

  /// At a first sign-in, also creates `people/{uid}` named from the account
  /// (data-model.md). If their document can't be read or created, signs them
  /// out again.
  @override
  Future<SignedIn?> signIn(SignInMethod method) async {
    final sheet = switch (method) {
      SignInMethod.google => _google,
      SignInMethod.apple => _apple,
    };
    try {
      final user = (await sheet())?.user;
      return user == null ? null : await _signedInOrOut(user);
    } on FirebaseException catch (error) {
      if (_offlineCodes.contains(error.code)) throw const NotOnline();
      rethrow;
    }
  }

  /// Firebase Auth's and Firestore's error codes for having no connection.
  static const _offlineCodes = {'network-request-failed', 'unavailable'};

  Future<SignedIn> _signedInOrOut(User user) async {
    try {
      return await _signedIn(user);
    } on Object {
      try {
        await signOut();
      } on Object catch (_, stack) {
        reportFailure('Signing out', stack);
      }
      rethrow;
    }
  }

  Future<SignedIn> _signedIn(User user) async {
    final doc = _person(user.uid);
    if ((await doc.get()).exists) return const SignedIn(firstTime: false);
    await doc.set({
      PersonFields.displayName: accountDisplayName(user.displayName),
      PersonFields.households: <String>[],
    });
    return const SignedIn(firstTime: true);
  }

  /// Only the signed-in person writes on this phone, since signing out
  /// clears the cache, so every pending event write is theirs.
  @override
  Future<int> unsentChanges() async {
    final events = await _firestore
        .collectionGroup('events')
        .get(const GetOptions(source: Source.cache));
    return events.docs.where((doc) => doc.metadata.hasPendingWrites).length;
  }

  /// Clears the cache even when signing out of Firebase or Google fails, so
  /// no household records stay on the phone (research §12).
  @override
  Future<void> signOut() async {
    try {
      await _auth.signOut();
      await _signOutOfGoogle();
    } finally {
      await _clearCache();
    }
  }

  /// Leaves the name in households the person has left, where it stays for
  /// their events (research §8).
  @override
  Future<void> rename(String displayName) async {
    final name = validDisplayName(displayName);
    final uid = _auth.currentUser!.uid;
    final person = _person(uid);
    final households = ((await person.get()).data()![PersonFields.households]! as List)
        .cast<String>();
    final batch = _firestore.batch()..update(person, {PersonFields.displayName: name});
    for (final householdId in households) {
      if (await _isMember(householdId, uid)) {
        batch.set(_firestore.doc('${namesPath(householdId)}/$uid'), {NameFields.displayName: name});
      }
    }
    await batch.commit();
  }

  @override
  Future<void> deleteAccount() => throw UnimplementedError();

  /// The rules let a person read only their own membership in a household
  /// they are in, so a refused read means they are not.
  Future<bool> _isMember(String householdId, String uid) async {
    try {
      return (await _firestore.doc('${membersPath(householdId)}/$uid').get()).exists;
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') return false;
      rethrow;
    }
  }

  DocumentReference<Map<String, Object?>> _person(String uid) => _firestore.doc(personPath(uid));

  static Person _fromDoc(DocumentSnapshot<Map<String, Object?>> doc) =>
      Person(uid: doc.id, displayName: doc.data()![PersonFields.displayName]! as String);
}
