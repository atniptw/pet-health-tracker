// The doubles below stand in for Firestore classes cloud_firestore marks
// @sealed, as fake_cloud_firestore's own do.
// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/household/record_move.dart';
import 'package:pet_health_tracker/data/local/local_event_repository.dart';
import 'package:pet_health_tracker/data/local/local_event_type_repository.dart';
import 'package:pet_health_tracker/data/local/local_pet_repository.dart';
import 'package:pet_health_tracker/data/local/local_settings.dart';
import 'package:pet_health_tracker/data/local/phone_records.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/custom_type_id.dart';
import 'package:pet_health_tracker/domain/medical_event.dart';
import 'package:pet_health_tracker/domain/pet.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/test_database.dart';

final now = DateTime.utc(2026, 11, 14, 18);

/// [FakeFirebaseFirestore] that counts each batch's writes and can fail one.
class _Firestore extends FakeFirebaseFirestore {
  final batchSizes = <int>[];

  /// The batch whose commit fails, counted from 1.
  int? failingBatch;

  /// Runs before each batch is committed.
  Future<void> Function()? beforeCommit;

  /// Collections whose documents are still waiting to be sent.
  final unsent = <String>{};

  /// The sources collections were read from.
  final sources = <Source?>{};

  @override
  WriteBatch batch() => _Batch(this, super.batch());

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Collection(this, path, super.collection(path));
}

class _Batch extends Fake implements WriteBatch {
  _Batch(this._firestore, this._batch);

  final _Firestore _firestore;
  final WriteBatch _batch;
  int _size = 0;

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    _size++;
    _batch.set(document, data, options);
  }

  @override
  void update<T>(DocumentReference<T> document, T data) {
    _size++;
    _batch.update(document, data);
  }

  @override
  Future<void> commit() async {
    await _firestore.beforeCommit?.call();
    _firestore.batchSizes.add(_size);
    if (_firestore.batchSizes.length == _firestore.failingBatch) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    await _batch.commit();
  }
}

class _Collection extends Fake implements CollectionReference<Map<String, dynamic>> {
  _Collection(this._firestore, this._path, this._collection);

  final _Firestore _firestore;
  final String _path;
  final CollectionReference<Map<String, dynamic>> _collection;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) => _collection.doc(path);

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    _firestore.sources.add(options?.source);
    final docs = (await _collection.get(options)).docs;
    return _Docs([for (final doc in docs) _Doc(doc, _firestore.unsent.contains(_path))]);
  }
}

class _Docs extends Fake implements QuerySnapshot<Map<String, dynamic>> {
  _Docs(this.docs);

  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
}

class _Doc extends Fake implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _Doc(this._doc, bool pending) : metadata = _Metadata(pending);

  final QueryDocumentSnapshot<Map<String, dynamic>> _doc;

  @override
  final SnapshotMetadata metadata;

  @override
  String get id => _doc.id;

  @override
  Map<String, dynamic> data() => _doc.data();
}

class _Metadata extends Fake implements SnapshotMetadata {
  _Metadata(this.hasPendingWrites);

  @override
  final bool hasPendingWrites;
}

void main() {
  late _Firestore firestore;
  late Database db;
  late LocalPetRepository pets;
  late LocalEventTypeRepository types;
  late LocalEventRepository events;
  late PhoneRecords phone;
  late LocalSettings settings;
  late RecordMove move;

  setUp(() async {
    firestore = _Firestore();
    db = await openTestDatabase();
    var count = 0;
    String nextId() => 'id-${++count}';
    pets = LocalPetRepository(db, () => now, nextId);
    types = await LocalEventTypeRepository.open(db, nextId);
    events = LocalEventRepository(db, types, () => now, nextId);
    phone = PhoneRecords(db, types);
    settings = LocalSettings(db);
    move = RecordMove(firestore, phone, settings);
  });

  tearDown(() => db.close());

  Future<void> moveAll({Map<String, String> samePets = const {}}) =>
      move.into('h1', uid: 'u1', samePets: samePets);

  Future<Pet> addPet([String name = 'Max']) => pets.add(name: name, species: Species.dog);

  Future<MedicalEvent> log(Pet pet, {TypeChoice? type}) =>
      events.log(petId: pet.id, type: type ?? ExistingType('seizure'), occurredAt: now);

  /// Adds [count] events for [pet] to the phone in one go.
  Future<void> addEvents(Pet pet, int count) async {
    final batch = db.batch();
    for (var i = 0; i < count; i++) {
      batch.insert('events', {
        'id': 'event-$i',
        'pet_id': pet.id,
        'type_id': 'seizure',
        'occurred_at': now.millisecondsSinceEpoch,
        'created_at': now.millisecondsSinceEpoch,
        'updated_at': now.millisecondsSinceEpoch,
      });
    }
    await batch.commit(noResult: true);
  }

  Future<Map<String, Map<String, Object?>>> docs(
    String collection, [
    String householdId = 'h1',
  ]) async => {
    for (final doc
        in (await firestore.collection('households/$householdId/$collection').get()).docs)
      doc.id: doc.data(),
  };

  Future<void> expectPhoneEmpty() async {
    final left = await phone.read();
    expect([...left.pets, ...left.types, ...left.events], isEmpty);
  }

  test('002-FR-002: pets and events keep their ids and everything logged about them', () async {
    final max = await addPet();
    await pets.setArchived((await addPet('Bella')).id, true);
    final event = await events.log(
      petId: max.id,
      type: ExistingType('seizure'),
      occurredAt: now.subtract(const Duration(hours: 1)),
      details: {'kind': 'grand_mal', 'duration': 150},
      note: 'After breakfast',
    );

    await moveAll();

    final at = Timestamp.fromDate(now);
    expect(await docs('pets'), {
      max.id: {'name': 'Max', 'species': 'dog', 'archived': false, 'createdAt': at},
      'id-2': {'name': 'Bella', 'species': 'dog', 'archived': true, 'createdAt': at},
    });
    expect(await docs('events'), {
      event.id: {
        'petId': max.id,
        'typeId': 'seizure',
        'occurredAt': Timestamp.fromDate(event.occurredAt),
        'details': {'kind': 'grand_mal', 'duration': 150},
        'note': 'After breakfast',
        'createdAt': at,
        'updatedAt': at,
        'loggedBy': 'u1',
      },
    });
    await expectPhoneEmpty();
    expect(await settings.movingToHousehold(), isNull);
  });

  test('moves nothing from an empty phone', () async {
    await moveAll();

    expect(firestore.batchSizes, isEmpty);
    expect(await settings.movingToHousehold(), isNull);
  });

  group('custom types', () {
    final earShaking = customTypeId('ear shaking');

    Future<void> addHouseholdType({required bool removed}) => firestore
        .doc('households/h1/eventTypes/$earShaking')
        .set({'name': 'EAR shaking', 'matchKey': 'ear shaking', 'removed': removed});

    test('002-FR-002: a custom type gets its household id, and its events follow', () async {
      final event = await log(await addPet(), type: NewTypeName('Ear shaking'));

      await moveAll();

      expect(await docs('eventTypes'), {
        earShaking: {'name': 'Ear shaking', 'matchKey': 'ear shaking', 'removed': false},
      });
      expect((await docs('events'))[event.id]?['typeId'], earShaking);
    });

    test('002-FR-002: a phone type matching a household type becomes it', () async {
      await addHouseholdType(removed: false);
      final event = await log(await addPet(), type: NewTypeName('Ear shaking'));

      await moveAll();

      expect((await docs('eventTypes')).keys, [earShaking]);
      expect((await docs('eventTypes'))[earShaking]?['name'], 'EAR shaking');
      expect((await docs('events'))[event.id]?['typeId'], earShaking);
    });

    test("a type on the phone's list puts back a matching one the household removed", () async {
      await addHouseholdType(removed: true);
      await log(await addPet(), type: NewTypeName('Ear shaking'));

      await moveAll();

      expect((await docs('eventTypes'))[earShaking]?['removed'], isFalse);
    });

    test('a type removed on the phone stays removed, and keeps its name for its events', () async {
      final event = await log(await addPet(), type: NewTypeName('Ear shaking'));
      await types.remove(event.typeId);

      await moveAll();

      expect(await docs('eventTypes'), {
        earShaking: {'name': 'Ear shaking', 'matchKey': 'ear shaking', 'removed': true},
      });
    });

    test("a type removed on the phone leaves the household's matching one on its list", () async {
      await addHouseholdType(removed: false);
      final event = await log(await addPet(), type: NewTypeName('Ear shaking'));
      await types.remove(event.typeId);

      await moveAll();

      expect((await docs('eventTypes'))[earShaking]?['removed'], isFalse);
    });
  });

  test(
    "002-FR-002: a matched pet isn't added, and its events go onto the household's pet",
    () async {
      final max = await addPet();
      final bella = await addPet('Bella');
      final maxEvent = await log(max);
      final bellaEvent = await log(bella);

      await moveAll(samePets: {max.id: 'home-max'});

      expect((await docs('pets')).keys, [bella.id]);
      final moved = await docs('events');
      expect(moved[maxEvent.id]?['petId'], 'home-max');
      expect(moved[bellaEvent.id]?['petId'], bella.id);
      await expectPhoneEmpty();
    },
  );

  group('batches', () {
    test('002-SC-004: more than 500 records move in batches of up to 500', () async {
      await addEvents(await addPet(), 1000);

      await moveAll();

      expect(firestore.batchSizes, [500, 500, 1]);
      expect(await docs('events'), hasLength(1000));
      await expectPhoneEmpty();
    });

    test('002-SC-004: the phone keeps every record, and the move, until the last batch', () async {
      await addEvents(await addPet(), 600);
      final kept = <(int, String?)>[];
      firestore.beforeCommit = () async =>
          kept.add(((await phone.read()).events.length, await settings.movingToHousehold()));

      await moveAll();

      expect(kept, [(600, 'h1'), (600, 'h1')]);
    });

    test('reads the household from the server, so an offline phone fails at once', () async {
      await addPet();

      await moveAll();

      expect(firestore.sources, {Source.server});
    });
  });

  test('says each time the server has taken a batch', () async {
    await addEvents(await addPet(), 1000);
    final sent = <int>[];

    await move.into(
      'h1',
      uid: 'u1',
      samePets: const {},
      onProgress: () => sent.add(firestore.batchSizes.length),
    );

    expect(sent, [1, 2, 3]);
  });

  group('a move still running', () {
    late Completer<void> connection;
    late int waiting;
    late Future<void> first;

    /// Runs until [count] batches are waiting for [connection].
    Future<void> untilWaiting(int count) async {
      while (waiting < count) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    /// Starts a move of one pet, whose batch waits for [connection].
    Future<void> start() async {
      await addPet();
      connection = Completer();
      waiting = 0;
      firestore.beforeCommit = () {
        waiting++;
        return connection.future;
      };
      first = moveAll();
      await untilWaiting(1);
    }

    test('002-SC-004: is joined when run again, reporting to the later call', () async {
      await start();
      var progress = 0;

      final again = move.into('h1', uid: 'u1', samePets: const {}, onProgress: () => progress++);
      connection.complete();
      await Future.wait([first, again]);

      expect(firestore.batchSizes, [1]);
      expect(progress, 1);
      await expectPhoneEmpty();
    });

    for (final (whose, householdId, uid) in [
      ('into another household', 'h2', 'u1'),
      ('by someone else', 'h1', 'u2'),
    ]) {
      test('002-SC-004: holds back a move $whose, which moves nothing', () async {
        await firestore.doc('households/h1').set({'name': 'Home', 'ownerId': 'u1'});
        await start();
        var progress = 0;

        await expectLater(
          move.into(householdId, uid: uid, samePets: const {}, onProgress: () => progress++),
          throwsA(
            isA<AlreadyMoving>()
                .having((held) => held.householdId, 'householdId', 'h1')
                .having((held) => held.householdName, 'householdName', 'Home')
                .having((held) => held.done, 'done', same(first)),
          ),
        );
        connection.complete();
        await first;

        expect(waiting, 1);
        expect(progress, 0);
        expect(await docs('pets', 'h2'), isEmpty);
        expect((await docs('pets')).keys, ['id-1']);
      });
    }

    test('leaves out the name of a household that is gone', () async {
      await start();

      await expectLater(
        move.into('h2', uid: 'u1', samePets: const {}),
        throwsA(isA<AlreadyMoving>().having((held) => held.householdName, 'householdName', isNull)),
      );
      connection.complete();
      await first;
    });

    test('still reports to its own call while it holds another back', () async {
      var progress = 0;
      await start();
      final again = move.into('h1', uid: 'u1', samePets: const {}, onProgress: () => progress++);

      await expectLater(
        move.into('h2', uid: 'u1', samePets: const {}),
        throwsA(isA<AlreadyMoving>()),
      );
      connection.complete();
      await again;

      expect(progress, 1);
    });

    test('002-SC-004: tried again by the move it held back, carries on with its own matched pets, '
        'saved or not', () async {
      firestore.failingBatch = 1;
      final max = await addPet();
      final event = await log(max);
      connection = Completer();
      waiting = 0;
      firestore.beforeCommit = () {
        waiting++;
        return connection.future;
      };
      first = moveAll(samePets: {max.id: 'home-max'});
      await untilWaiting(1);
      final held = await move
          .into('h2', uid: 'u1', samePets: const {})
          .then<AlreadyMoving?>((_) => null, onError: (Object error) => error as AlreadyMoving);
      connection.complete();
      await expectLater(first, throwsA(isA<FirebaseException>()));
      await settings.clearMovingToHousehold();
      var progress = 0;

      await held!.tryAgain(() => progress++);

      expect((await docs('events'))[event.id], containsPair('petId', 'home-max'));
      expect((await docs('events'))[event.id], containsPair('loggedBy', 'u1'));
      expect(await docs('pets'), isEmpty);
      expect(await docs('events', 'h2'), isEmpty);
      expect(progress, 1);
      await expectPhoneEmpty();
    });

    test('once it has finished, no longer holds back a move into another household', () async {
      await start();
      connection.complete();
      await first;
      final bella = await addPet('Bella');

      await move.into('h2', uid: 'u1', samePets: const {});

      expect((await docs('pets', 'h2')).keys, [bella.id]);
    });

    test('once it has failed, no longer holds back a move into another household', () async {
      firestore.failingBatch = 1;
      await start();
      connection.complete();
      await expectLater(first, throwsA(isA<FirebaseException>()));

      await move.into('h2', uid: 'u1', samePets: const {});

      expect(await docs('pets', 'h2'), hasLength(1));
    });
  });

  group('a move interrupted after its first batch', () {
    late Pet max;
    late Pet bella;

    /// Moves 600 events of Max's, with the second batch failing.
    Future<void> interrupt({bool sameMax = false}) async {
      max = await addPet();
      bella = await addPet('Bella');
      await addEvents(max, 600);
      firestore.failingBatch = 2;
      await expectLater(
        moveAll(samePets: sameMax ? {max.id: 'home-max'} : const {}),
        throwsA(isA<FirebaseException>()),
      );
      expect((await phone.read()).events, hasLength(600));
      expect(await settings.movingToHousehold(), 'h1');
      firestore.batchSizes.clear();
      firestore.failingBatch = null;
    }

    test('002-SC-004: run again, leaves every record exactly once', () async {
      await interrupt();

      await moveAll();

      expect((await docs('pets')).keys, unorderedEquals([max.id, bella.id]));
      expect(
        (await docs('events')).keys,
        unorderedEquals([for (var i = 0; i < 600; i++) 'event-$i']),
      );
      await expectPhoneEmpty();
      expect(await settings.movingToHousehold(), isNull);
    });

    test('002-SC-004: run again, keeps to the matched pets it started with', () async {
      await interrupt(sameMax: true);

      await moveAll();

      expect((await docs('pets')).keys, [bella.id]);
      expect((await docs('events')).values.map((event) => event['petId']).toSet(), {'home-max'});
    });

    test("002-SC-004: run again, keeps members' changes to what has arrived", () async {
      await interrupt();
      await firestore.doc('households/h1/pets/${max.id}').update({'name': 'Maximus'});
      await firestore.doc('households/h1/events/event-0').update({
        'note': 'Edited',
        'editedBy': 'u2',
      });

      await moveAll();

      expect(firestore.batchSizes, [102]);
      expect((await docs('pets'))[max.id]?['name'], 'Maximus');
      expect((await docs('events'))['event-0']?['note'], 'Edited');
      expect(await docs('events'), hasLength(600));
    });

    test('002-SC-004: run again by someone else, sends only what has not arrived', () async {
      await interrupt();

      await move.into('h1', uid: 'u2', samePets: const {});

      expect(firestore.batchSizes, [102]);
      final moved = await docs('events');
      expect(moved, hasLength(600));
      expect(moved.values.where((event) => event['loggedBy'] == 'u1'), hasLength(498));
      expect(moved.values.where((event) => event['loggedBy'] == 'u2'), hasLength(102));
    });

    test('a move into another household starts afresh, with its own matched pets', () async {
      await interrupt(sameMax: true);

      await move.into('h2', uid: 'u1', samePets: const {});

      expect((await docs('pets', 'h2')).keys, unorderedEquals([max.id, bella.id]));
      final moved = await docs('events', 'h2');
      expect(moved, hasLength(600));
      expect(moved.values.map((event) => event['petId']).toSet(), {max.id});
    });

    test("002-SC-004: run again, sends again what hasn't reached the server", () async {
      await interrupt();
      firestore.unsent.addAll(['households/h1/pets', 'households/h1/events']);

      await moveAll();

      expect(firestore.batchSizes, [500, 102]);
    });
  });
}
