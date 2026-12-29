// The doubles below stand in for Firestore classes cloud_firestore marks
// @sealed, as fake_cloud_firestore's own do.
// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/household/household_repository.dart';
import 'package:pet_health_tracker/data/local/local_event_repository.dart';
import 'package:pet_health_tracker/data/local/local_event_type_repository.dart';
import 'package:pet_health_tracker/data/local/local_pet_repository.dart';
import 'package:pet_health_tracker/data/local/local_settings.dart';
import 'package:pet_health_tracker/data/local/phone_records.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/household.dart';
import 'package:pet_health_tracker/domain/pet.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/test_database.dart';

final now = DateTime.utc(2026, 11, 14, 18);

typedef _Data = Map<String, dynamic>;

FirebaseException _failure(String code) => FirebaseException(plugin: 'cloud_firestore', code: code);

/// [FakeFirebaseFirestore] that can go offline, and whose documents in
/// [snapshots] are followed through the streams there.
class _Firestore extends FakeFirebaseFirestore {
  /// Whether reads from the server fail, while the phone still has its cache.
  bool offline = false;

  /// Whether reads from the server are never answered, as when Firestore's
  /// cache is cleared meanwhile.
  bool unanswered = false;

  /// The reads not answered, for a test to end.
  final lost = <Completer<Object?>>[];

  Future<T> _fromServer<T>() {
    if (!unanswered) return Future.error(_failure('unavailable'));
    final read = Completer<T>();
    lost.add(read);
    return read.future;
  }

  final snapshots = <String, Stream<DocumentSnapshot<_Data>> Function(bool metadataChanges)>{};

  @override
  DocumentReference<_Data> doc(String documentPath) {
    final doc = super.doc(documentPath);
    final followed = snapshots[documentPath];
    if (followed != null) return _FollowedDoc(followed);
    return offline || unanswered ? _OfflineDoc(this, doc) : doc;
  }

  @override
  CollectionReference<_Data> collection(String collectionPath) {
    final collection = super.collection(collectionPath);
    return offline || unanswered ? _OfflineCollection(this, collection) : collection;
  }
}

class _FollowedDoc extends Fake implements DocumentReference<_Data> {
  _FollowedDoc(this._snapshots);

  final Stream<DocumentSnapshot<_Data>> Function(bool metadataChanges) _snapshots;

  @override
  Stream<DocumentSnapshot<_Data>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => _snapshots(includeMetadataChanges);
}

class _OfflineDoc extends Fake implements DocumentReference<_Data> {
  _OfflineDoc(this._firestore, this._doc);

  final _Firestore _firestore;
  final DocumentReference<_Data> _doc;

  @override
  Future<DocumentSnapshot<_Data>> get([GetOptions? options]) =>
      options?.source == Source.server ? _firestore._fromServer() : _doc.get();
}

class _OfflineCollection extends Fake implements CollectionReference<_Data> {
  _OfflineCollection(this._firestore, this._collection);

  final _Firestore _firestore;
  final CollectionReference<_Data> _collection;

  @override
  Future<QuerySnapshot<_Data>> get([GetOptions? options]) =>
      options?.source == Source.server ? _firestore._fromServer() : _collection.get();
}

class _Snapshot extends Fake implements DocumentSnapshot<_Data> {
  _Snapshot(this.id, this._data, {bool pending = false}) : metadata = _Metadata(pending);

  final _Data _data;

  @override
  final String id;

  @override
  final SnapshotMetadata metadata;

  @override
  bool get exists => true;

  @override
  _Data data() => _data;
}

class _Metadata extends Fake implements SnapshotMetadata {
  _Metadata(this.hasPendingWrites);

  @override
  final bool hasPendingWrites;

  @override
  bool get isFromCache => false;
}

void main() {
  late _Firestore firestore;
  late Database db;
  late LocalPetRepository pets;
  late LocalEventRepository events;
  late MockFirebaseAuth auth;
  late FirestoreHouseholdRepository repo;

  setUp(() async {
    firestore = _Firestore();
    db = await openTestDatabase();
    var count = 0;
    String nextId() => 'phone-${++count}';
    pets = LocalPetRepository(db, () => now, nextId);
    final types = await LocalEventTypeRepository.open(db, nextId);
    events = LocalEventRepository(db, types, () => now, nextId);
    auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1'));
    var households = 0;
    repo = FirestoreHouseholdRepository(
      auth,
      firestore,
      PhoneRecords(db, types),
      LocalSettings(db),
      () => ++households == 1 ? 'new-home' : 'new-home-$households',
    );
    await firestore.doc('people/u1').set({
      'displayName': 'Sam',
      'households': ['h1'],
    });
  });

  tearDown(() => db.close());

  Future<Map<String, Object?>?> doc(String path) async => (await firestore.doc(path).get()).data();

  Future<List<String>> ids(String collection) async => [
    for (final doc in (await firestore.collection(collection).get()).docs) doc.id,
  ];

  Future<void> addHousehold(String id, String name) =>
      firestore.doc('households/$id').set({'name': name, 'ownerId': 'u1'});

  Future<void> addMember(String uid, String role, String name) async {
    await firestore.doc('households/h1/members/$uid').set({'role': role});
    await firestore.doc('households/h1/names/$uid').set({'displayName': name});
  }

  Future<void> addHouseholdPet(String id, String name, {bool archived = false}) =>
      firestore.doc('households/h1/pets/$id').set({
        'name': name,
        'species': 'dog',
        'archived': archived,
        'createdAt': Timestamp.fromDate(now),
      });

  /// Has the rules let the person read [path] once, as [data], then refuse it.
  void refuseAfter(String path, _Data data) {
    firestore.snapshots[path] = (_) async* {
      yield _Snapshot(path.split('/').last, data);
      throw _failure('permission-denied');
    };
  }

  /// Everything [stream] has emitted, as it grows.
  List<T> collect<T>(Stream<T> stream) {
    final seen = <T>[];
    final subscription = stream.listen(seen.add);
    addTearDown(subscription.cancel);
    return seen;
  }

  group('create', () {
    test(
      '002-US1-S1: makes the person the owner of a household holding their pets and events',
      () async {
        final max = await pets.add(name: 'Max', species: Species.dog);
        final event = await events.log(
          petId: max.id,
          type: ExistingType('seizure'),
          occurredAt: now,
        );

        final household = await repo.create();
        await repo.bringPhoneRecords(household.id);

        expect(household, const Household(id: 'new-home', name: "Sam's household", ownerId: 'u1'));
        expect(await doc('households/new-home'), {
          'name': "Sam's household",
          'ownerId': 'u1',
          'createdAt': isA<Timestamp>(),
        });
        expect(await doc('households/new-home/members/u1'), {
          'role': 'owner',
          'joinedAt': isA<Timestamp>(),
        });
        expect(await doc('households/new-home/names/u1'), {'displayName': 'Sam'});
        expect((await doc('people/u1'))?['households'], ['h1', 'new-home']);
        expect(await ids('households/new-home/pets'), [max.id]);
        expect(await ids('households/new-home/events'), [event.id]);
        expect(await pets.watchActive().first, isEmpty);
      },
    );

    test('002-US1-S2: makes an empty household when the phone has no pets', () async {
      await repo.create();
      await repo.bringPhoneRecords('new-home');

      expect((await doc('households/new-home'))?['ownerId'], 'u1');
      expect(await ids('households/new-home/pets'), isEmpty);
    });

    test("leaves the phone's records there for bringPhoneRecords", () async {
      final max = await pets.add(name: 'Max', species: Species.dog);

      await repo.create();

      expect(await ids('households/new-home/pets'), isEmpty);
      expect(await pets.watchActive().first, [max]);
    });

    test('002-SC-004: run again while or after one is created, returns that one', () async {
      final both = await Future.wait([repo.create(), repo.create()]);

      expect(both.map((household) => household.id), ['new-home', 'new-home']);
      expect((await repo.create()).id, 'new-home');
      expect(await ids('households'), ['new-home']);
    });
  });

  test('002-SC-004: after signing out and in again, creating and moving start afresh rather than '
      'waiting for an answer that was lost', () async {
    final max = await pets.add(name: 'Max', species: Species.dog);
    firestore.unanswered = true;
    unawaited(repo.create());
    unawaited(repo.bringPhoneRecords('h1'));
    await pumpEventQueue();

    await auth.signOut();
    await pumpEventQueue();
    await auth.signInWithCredential(null);
    firestore.unanswered = false;

    expect((await repo.create()).ownerId, 'u1');
    await repo.bringPhoneRecords('h1');
    expect(await ids('households/h1/pets'), [max.id]);
  });

  test('002-SC-004: a creation from before signing out that ends late leaves the one running to '
      'be joined', () async {
    firestore.unanswered = true;
    final before = repo.create();
    await auth.signOut();
    await pumpEventQueue();
    await auth.signInWithCredential(null);
    final running = repo.create();

    firestore.lost.first.completeError(_failure('cancelled'));
    await expectLater(before, throwsA(isA<FirebaseException>()));

    expect(repo.create(), same(running));
  });

  test("002-SC-004: create makes no household while the phone's records are moving into another, "
      'and works once that move has ended', () async {
    await addHousehold('h1', 'Home');
    firestore.unanswered = true;
    final moving = repo.bringPhoneRecords('h1');
    await pumpEventQueue();
    firestore.unanswered = false;

    await expectLater(
      repo.create(),
      throwsA(isA<AlreadyMoving>().having((held) => held.householdId, 'householdId', 'h1')),
    );
    expect(await ids('households'), ['h1']);

    firestore.lost.single.completeError(_failure('unavailable'));
    await expectLater(moving, throwsA(isA<FirebaseException>()));
    expect((await repo.create()).id, 'new-home');
  });

  test('create fails offline, starting no household, and works once online', () async {
    firestore.offline = true;

    await expectLater(repo.create(), throwsA(isA<FirebaseException>()));

    firestore.offline = false;
    expect(await ids('households'), isEmpty);
    expect((await repo.create()).name, "Sam's household");
  });

  test("002-FR-002: bringPhoneRecords moves the phone's records, logged by the person", () async {
    final max = await pets.add(name: 'Max', species: Species.dog);
    final event = await events.log(petId: max.id, type: ExistingType('seizure'), occurredAt: now);

    await repo.bringPhoneRecords('h1', samePets: {max.id: 'home-max'});

    expect(await ids('households/h1/pets'), isEmpty);
    final moved = await doc('households/h1/events/${event.id}');
    expect(moved?['petId'], 'home-max');
    expect(moved?['loggedBy'], 'u1');
  });

  group('samePets', () {
    test('002-SC-004: asks nothing about a household a move into is unfinished', () async {
      await pets.add(name: 'Max', species: Species.dog);
      await addHouseholdPet('home-max', 'Max');
      expect(await repo.samePets('h1'), hasLength(1));

      await LocalSettings(db).setMovingToHousehold('h1');
      expect(await repo.samePets('h1'), isEmpty);

      await LocalSettings(db).setMovingToHousehold('h2');
      expect(await repo.samePets('h1'), hasLength(1));
    });

    test('002-FR-002: finds pets with the same name, trimmed and ignoring case', () async {
      final max = await pets.add(name: 'max', species: Species.dog);
      final bella = await pets.add(name: 'Bella', species: Species.cat);
      await pets.add(name: 'Rex', species: Species.dog);
      await addHouseholdPet('home-max', ' MAX ');
      await addHouseholdPet('home-bella', 'Bella', archived: true);
      await addHouseholdPet('home-luna', 'Luna');

      expect(await repo.samePets('h1'), [
        SamePetQuestion(
          phonePetId: bella.id,
          phonePetName: 'Bella',
          householdPetId: 'home-bella',
          householdPetName: 'Bella',
        ),
        SamePetQuestion(
          phonePetId: max.id,
          phonePetName: 'max',
          householdPetId: 'home-max',
          householdPetName: ' MAX ',
        ),
      ]);
    });

    test('asks about each household pet with the name, in a steady order', () async {
      await pets.add(name: 'Max', species: Species.dog);
      await addHouseholdPet('home-2', 'Max');
      await addHouseholdPet('home-1', 'Max');

      final questions = await repo.samePets('h1');

      expect(questions.map((question) => question.householdPetId), ['home-1', 'home-2']);
    });
  });

  test('samePets fails offline, when the phone may not have every household pet', () async {
    firestore.offline = true;

    await expectLater(repo.samePets('h1'), throwsA(isA<FirebaseException>()));
  });

  test('watchMine lists a new household once the server has it', () async {
    await addHousehold('h1', 'Home');
    const listed = {
      'households': ['h1'],
    };
    firestore.snapshots['people/u1'] = (metadataChanges) => Stream.fromIterable([
      _Snapshot('u1', listed, pending: true),
      // Firestore reports the write reaching the server as a metadata change.
      if (metadataChanges) _Snapshot('u1', listed),
    ]);

    final seen = collect(repo.watchMine());
    await pumpEventQueue();

    expect(seen.map((households) => households.single.name), ['Home']);
  });

  test("watchMine follows the person's households, by name", () async {
    await addHousehold('h1', 'Mum');
    final seen = collect(repo.watchMine());
    await pumpEventQueue();

    await repo.create();
    await pumpEventQueue();

    expect(seen.first.map((household) => household.name), ['Mum']);
    expect(seen.last.map((household) => household.name), ['Mum', "Sam's household"]);
  });

  test('watch follows the household, and is null once it is deleted', () async {
    await addHousehold('h1', 'Home');
    final seen = collect(repo.watch('h1'));
    await pumpEventQueue();

    await firestore.doc('households/h1').update({'name': 'Our place'});
    await pumpEventQueue();
    await firestore.doc('households/h1').delete();
    await pumpEventQueue();

    expect(seen, [
      const Household(id: 'h1', name: 'Home', ownerId: 'u1'),
      const Household(id: 'h1', name: 'Our place', ownerId: 'u1'),
      null,
    ]);
  });

  test('watch is null once the rules refuse a removed member', () {
    refuseAfter('households/h1', {'name': 'Home', 'ownerId': 'u2'});

    expect(
      repo.watch('h1'),
      emitsInOrder([const Household(id: 'h1', name: 'Home', ownerId: 'u2'), null, emitsDone]),
    );
  });

  test('watchMyMembership is null once the rules refuse a removed member', () {
    refuseAfter('households/h1/members/u1', {'role': 'member'});

    expect(
      repo.watchMyMembership('h1'),
      emitsInOrder([const Membership(uid: 'u1', role: Role.member), null, emitsDone]),
    );
  });

  group('watchMembers', () {
    test('keeps members with the same name and level in a steady order', () async {
      await addMember('u3', 'member', 'Ann');
      await addMember('u2', 'member', 'ann');

      final members = await repo.watchMembers('h1').first;

      expect(members.map((member) => member.uid), ['u2', 'u3']);
    });

    test('lists the owner, then admins, then members, each by name', () async {
      await addMember('u5', 'member', 'zoe');
      await addMember('u4', 'member', 'Ann');
      await addMember('u3', 'admin', 'Yan');
      await addMember('u2', 'admin', 'Bob');
      await addMember('u1', 'owner', 'Sam');

      final members = await repo.watchMembers('h1').first;

      expect(members, const [
        Member(uid: 'u1', displayName: 'Sam', role: Role.owner),
        Member(uid: 'u2', displayName: 'Bob', role: Role.admin),
        Member(uid: 'u3', displayName: 'Yan', role: Role.admin),
        Member(uid: 'u4', displayName: 'Ann', role: Role.member),
        Member(uid: 'u5', displayName: 'zoe', role: Role.member),
      ]);
    });

    test('follows levels and names, listing someone new once their name arrives', () async {
      await addMember('u1', 'owner', 'Sam');
      final seen = collect(repo.watchMembers('h1'));
      await pumpEventQueue();

      await firestore.doc('households/h1/members/u2').set({'role': 'member'});
      await pumpEventQueue();
      expect(seen.last.map((member) => member.displayName), ['Sam']);

      await firestore.doc('households/h1/names/u2').set({'displayName': 'Bob'});
      await firestore.doc('households/h1/members/u2').update({'role': 'admin'});
      await pumpEventQueue();
      expect(seen.last.last, const Member(uid: 'u2', displayName: 'Bob', role: Role.admin));
    });

    test('leaves out someone who has left, whose name stays', () async {
      await addMember('u1', 'owner', 'Sam');
      await firestore.doc('households/h1/names/u2').set({'displayName': 'Bob'});

      final members = await repo.watchMembers('h1').first;

      expect(members.map((member) => member.displayName), ['Sam']);
    });
  });

  test('watchNames has every name, including those of former members', () async {
    await addMember('u1', 'owner', 'Sam');
    await firestore.doc('households/h1/names/u2').set({'displayName': 'Bob'});

    expect(await repo.watchNames('h1').first, {'u1': 'Sam', 'u2': 'Bob'});
  });

  test("watchMyMembership follows the person's level, and is null once removed", () async {
    await addMember('u1', 'member', 'Sam');
    final seen = collect(repo.watchMyMembership('h1'));
    await pumpEventQueue();

    await firestore.doc('households/h1/members/u1').update({'role': 'admin'});
    await pumpEventQueue();
    await firestore.doc('households/h1/members/u1').delete();
    await pumpEventQueue();

    expect(seen, [
      const Membership(uid: 'u1', role: Role.member),
      const Membership(uid: 'u1', role: Role.admin),
      null,
    ]);
  });

  test('002-FR-003: rename saves the trimmed name and nothing else', () async {
    await addHousehold('h1', 'Home');

    await repo.rename('h1', ' The Smiths ');

    expect(await doc('households/h1'), {'name': 'The Smiths', 'ownerId': 'u1'});
  });

  test('002-FR-003: rename refuses a blank or 41-character name and changes nothing', () async {
    await addHousehold('h1', 'Home');

    await expectLater(repo.rename('h1', '  '), throwsArgumentError);
    await expectLater(repo.rename('h1', 'a' * 41), throwsArgumentError);

    expect((await doc('households/h1'))?['name'], 'Home');
  });

  test('the other actions on an existing household are not available', () {
    expect(() => repo.setRole('h1', 'u2', Role.admin), throwsUnimplementedError);
    expect(() => repo.handOver('h1', 'u2'), throwsUnimplementedError);
    expect(() => repo.remove('h1', 'u2'), throwsUnimplementedError);
    expect(() => repo.leave('h1'), throwsUnimplementedError);
    expect(() => repo.delete('h1'), throwsUnimplementedError);
  });
}
