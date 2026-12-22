// The doubles below stand in for Firestore classes cloud_firestore marks
// @sealed, as fake_cloud_firestore's own do.
// ignore_for_file: subtype_of_sealed_class

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/household/account_repository.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/person.dart';

/// [FakeFirebaseFirestore], whose snapshots never have pending writes, with
/// the phone's cached events given as [pendingEvents] and [sentEvents], and
/// reads of the documents in [refused] failing.
class _Firestore extends FakeFirebaseFirestore {
  int pendingEvents = 0;
  int sentEvents = 0;

  /// Error codes for reads of these documents.
  final refused = <String, String>{};
  GetOptions? eventsReadWith;

  @override
  CollectionReference<Map<String, dynamic>> collectionGroup(String collectionPath) {
    expect(collectionPath, 'events');
    return _CachedEvents(this);
  }

  @override
  DocumentReference<Map<String, dynamic>> doc(String documentPath) =>
      refused.containsKey(documentPath)
      ? _RefusedDoc(refused[documentPath]!)
      : super.doc(documentPath);
}

class _CachedEvents extends Fake implements CollectionReference<Map<String, dynamic>> {
  _CachedEvents(this._firestore);

  final _Firestore _firestore;

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    _firestore.eventsReadWith = options;
    return _Events([
      for (var i = 0; i < _firestore.pendingEvents; i++) _Event(pending: true),
      for (var i = 0; i < _firestore.sentEvents; i++) _Event(pending: false),
    ]);
  }
}

class _Events extends Fake implements QuerySnapshot<Map<String, dynamic>> {
  _Events(this.docs);

  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
}

class _Event extends Fake implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _Event({required bool pending}) : metadata = _Metadata(pending);

  @override
  final SnapshotMetadata metadata;
}

class _Metadata extends Fake implements SnapshotMetadata {
  _Metadata(this.hasPendingWrites);

  @override
  final bool hasPendingWrites;
}

class _RefusedDoc extends Fake implements DocumentReference<Map<String, dynamic>> {
  _RefusedDoc(this._code);

  final String _code;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) =>
      Future.error(FirebaseException(plugin: 'cloud_firestore', code: _code));
}

void main() {
  late _Firestore firestore;
  late MockFirebaseAuth auth;
  late List<String> calls;
  late FirestoreAccountRepository repo;

  /// A sign-in sheet that signs in to [auth] as [auth]'s mock user.
  Future<UserCredential?> signInSheet(String name) async {
    calls.add(name);
    return auth.signInWithCredential(null);
  }

  /// [step], noting whether Firebase was still signed in when it ran.
  String signedOutOf(String step) => auth.currentUser == null ? step : '$step while signed in';

  FirestoreAccountRepository repoWith({
    SignInSheet? google,
    SignInSheet? apple,
    Future<void> Function()? signOutOfGoogle,
  }) => FirestoreAccountRepository(
    auth,
    firestore,
    google: google ?? () => signInSheet('google'),
    apple: apple ?? () => signInSheet('apple'),
    signOutOfGoogle: signOutOfGoogle ?? () async => calls.add(signedOutOf('Google')),
    clearCache: () async => calls.add(signedOutOf('clearCache')),
  );

  Future<void> addPerson(String uid, String name, List<String> households) =>
      firestore.doc('people/$uid').set({'displayName': name, 'households': households});

  Future<void> addMember(String householdId, String uid, String name) async {
    await firestore.doc('households/$householdId/members/$uid').set({'role': 'member'});
    await firestore.doc('households/$householdId/names/$uid').set({'displayName': name});
  }

  setUp(() {
    firestore = _Firestore();
    auth = MockFirebaseAuth(
      mockUser: MockUser(uid: 'u1', displayName: 'Sam Smith'),
    );
    calls = [];
    repo = repoWith();
  });

  group('signIn', () {
    test('002-FR-001: signs in with Google through the Google sheet', () async {
      await repo.signIn(SignInMethod.google);

      expect(calls, ['google']);
      expect(auth.currentUser?.uid, 'u1');
    });

    test('002-FR-001: signs in with Apple through the Apple sheet', () async {
      await repo.signIn(SignInMethod.apple);

      expect(calls, ['apple']);
      expect(auth.currentUser?.uid, 'u1');
    });

    test('002-FR-001: returns null and stays signed out when the sheet is closed', () async {
      repo = repoWith(google: () async => null);

      expect(await repo.signIn(SignInMethod.google), isNull);
      expect(auth.currentUser, isNull);
      expect((await firestore.collection('people').get()).docs, isEmpty);
    });

    test('without a connection, throws NotOnline from the sheet or the read after it', () async {
      repo = repoWith(
        google: () async => throw FirebaseAuthException(code: 'network-request-failed'),
      );
      await expectLater(repo.signIn(SignInMethod.google), throwsA(isA<NotOnline>()));

      firestore.refused['people/u1'] = 'unavailable';
      await expectLater(repo.signIn(SignInMethod.apple), throwsA(isA<NotOnline>()));
    });

    test("signs out again and clears the cache when the person can't be read", () async {
      firestore.refused['people/u1'] = 'permission-denied';

      await expectLater(
        repo.signIn(SignInMethod.google),
        throwsA(isA<FirebaseException>().having((e) => e.code, 'code', 'permission-denied')),
      );

      expect(auth.currentUser, isNull);
      expect(calls, ['google', 'Google', 'clearCache']);
    });

    test('a failure to sign out again is reported, and the first error thrown', () async {
      firestore.refused['people/u1'] = 'unavailable';
      repo = repoWith(signOutOfGoogle: () => Future.error(Exception('Play services')));
      final reported = <Object>[];
      final onError = FlutterError.onError;
      FlutterError.onError = (details) => reported.add(details.exception);
      addTearDown(() => FlutterError.onError = onError);

      await expectLater(repo.signIn(SignInMethod.google), throwsA(isA<NotOnline>()));

      expect(
        reported.single,
        isA<StateError>().having((e) => e.message, 'message', 'Signing out failed'),
      );
    });

    test('a sign-in that fails for another reason throws its own error', () async {
      repo = repoWith(google: () async => throw FirebaseAuthException(code: 'user-disabled'));

      await expectLater(
        repo.signIn(SignInMethod.google),
        throwsA(isA<FirebaseAuthException>().having((e) => e.code, 'code', 'user-disabled')),
      );
    });

    test('002-FR-012: a first sign-in creates people/{uid} named from the account', () async {
      final signedIn = await repo.signIn(SignInMethod.google);

      expect(signedIn, const SignedIn(firstTime: true));
      expect((await firestore.doc('people/u1').get()).data(), {
        'displayName': 'Sam Smith',
        'households': <String>[],
      });
    });

    test('002-FR-012: a first sign-in with an account with no name is named Me', () async {
      auth = MockFirebaseAuth(mockUser: MockUser(uid: 'u1'));
      repo = repoWith();

      await repo.signIn(SignInMethod.apple);

      expect((await firestore.doc('people/u1').get()).data()?['displayName'], 'Me');
    });

    test('002-FR-012: a later sign-in keeps the chosen name and households', () async {
      await addPerson('u1', 'Sam', ['h1']);

      final signedIn = await repo.signIn(SignInMethod.google);

      expect(signedIn, const SignedIn(firstTime: false));
      expect((await firestore.doc('people/u1').get()).data(), {
        'displayName': 'Sam',
        'households': ['h1'],
      });
    });
  });

  group('watchPerson', () {
    late List<Person?> seen;

    setUp(() {
      seen = [];
      final people = repo.watchPerson().listen(seen.add);
      addTearDown(people.cancel);
    });

    test('is null while signed out', () async {
      await pumpEventQueue();

      expect(seen, [null]);
    });

    test('002-FR-012: follows people/{uid} once signed in', () async {
      await addPerson('u1', 'Sam', []);

      await repo.signIn(SignInMethod.google);
      await pumpEventQueue();
      expect(seen.last, const Person(uid: 'u1', displayName: 'Sam'));

      await firestore.doc('people/u1').update({'displayName': 'Sammy'});
      await pumpEventQueue();
      expect(seen.last, const Person(uid: 'u1', displayName: 'Sammy'));
    });

    test('is null again after signing out', () async {
      await repo.signIn(SignInMethod.google);
      await pumpEventQueue();
      expect(seen.last, isA<Person>());

      await repo.signOut();
      await pumpEventQueue();
      expect(seen.last, isNull);
    });

    test('stops following people/{uid} after signing out', () async {
      await repo.signIn(SignInMethod.google);
      await repo.signOut();
      await pumpEventQueue();
      final before = seen.length;

      await firestore.doc('people/u1').update({'displayName': 'Sammy'});
      await pumpEventQueue();
      expect(seen, hasLength(before));
    });
  });

  group('rename', () {
    setUp(() async {
      await repo.signIn(SignInMethod.google);
    });

    test('002-FR-012: saves the trimmed name to people/{uid}', () async {
      await repo.rename('  Sam  ');

      expect((await firestore.doc('people/u1').get()).data()?['displayName'], 'Sam');
    });

    test('002-FR-012: updates the name in every household the person is in', () async {
      await addPerson('u1', 'Sam Smith', ['h1', 'h2']);
      await addMember('h1', 'u1', 'Sam Smith');
      await addMember('h2', 'u1', 'Sam Smith');

      await repo.rename('Sam');

      expect((await firestore.doc('households/h1/names/u1').get()).data(), {'displayName': 'Sam'});
      expect((await firestore.doc('households/h2/names/u1').get()).data(), {'displayName': 'Sam'});
      expect((await firestore.doc('people/u1').get()).data()?['households'], ['h1', 'h2']);
    });

    test('002-FR-012: keeps the old name in a household the person has left', () async {
      await addPerson('u1', 'Sam Smith', ['h1', 'h2']);
      await addMember('h1', 'u1', 'Sam Smith');
      await firestore.doc('households/h2/names/u1').set({'displayName': 'Sam Smith'});

      await repo.rename('Sam');

      expect((await firestore.doc('households/h1/names/u1').get()).data(), {'displayName': 'Sam'});
      expect((await firestore.doc('households/h2/names/u1').get()).data(), {
        'displayName': 'Sam Smith',
      });
    });

    test('002-FR-012: skips a household whose rules refuse reading the membership', () async {
      await addPerson('u1', 'Sam Smith', ['h1', 'h2']);
      await addMember('h1', 'u1', 'Sam Smith');
      await firestore.doc('households/h2/names/u1').set({'displayName': 'Sam Smith'});
      firestore.refused['households/h2/members/u1'] = 'permission-denied';

      await repo.rename('Sam');

      expect((await firestore.doc('households/h1/names/u1').get()).data(), {'displayName': 'Sam'});
      expect((await firestore.doc('households/h2/names/u1').get()).data(), {
        'displayName': 'Sam Smith',
      });
    });

    test("fails, changing no name, when a membership can't be read for another reason", () async {
      await addPerson('u1', 'Sam Smith', ['h1', 'h2']);
      await addMember('h1', 'u1', 'Sam Smith');
      await addMember('h2', 'u1', 'Sam Smith');
      firestore.refused['households/h2/members/u1'] = 'unavailable';

      await expectLater(repo.rename('Sam'), throwsA(isA<FirebaseException>()));

      expect((await firestore.doc('people/u1').get()).data()?['displayName'], 'Sam Smith');
      expect((await firestore.doc('households/h1/names/u1').get()).data(), {
        'displayName': 'Sam Smith',
      });
    });

    test('002-FR-012: refuses a blank or 41-character name and changes nothing', () async {
      await expectLater(repo.rename('   '), throwsArgumentError);
      await expectLater(repo.rename('a' * 41), throwsArgumentError);

      expect((await firestore.doc('people/u1').get()).data()?['displayName'], 'Sam Smith');
    });
  });

  group('unsentChanges', () {
    test("counts the phone's cached events with pending writes", () async {
      firestore
        ..pendingEvents = 2
        ..sentEvents = 3;

      expect(await repo.unsentChanges(), 2);
    });

    test("reads the phone's cache, so it answers offline", () async {
      await repo.unsentChanges();

      expect(firestore.eventsReadWith?.source, Source.cache);
    });

    test('is 0 when everything has been sent', () async {
      firestore.sentEvents = 3;

      expect(await repo.unsentChanges(), 0);
    });
  });

  group('signOut', () {
    test("signs out of Firebase and Google, then clears Firestore's cache", () async {
      await repo.signIn(SignInMethod.google);
      calls.clear();

      await repo.signOut();

      expect(auth.currentUser, isNull);
      expect(calls, ['Google', 'clearCache']);
    });

    test("clears Firestore's cache even when signing out of Google fails", () async {
      repo = repoWith(signOutOfGoogle: () => Future.error(Exception('Play services')));
      await repo.signIn(SignInMethod.google);
      calls.clear();

      await expectLater(repo.signOut(), throwsException);

      expect(calls, ['clearCache']);
    });
  });

  test('deleteAccount is not available', () {
    expect(repo.deleteAccount, throwsUnimplementedError);
  });
}
