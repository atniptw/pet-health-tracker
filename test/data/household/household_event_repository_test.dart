import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/household/household_event_repository.dart';
import 'package:pet_health_tracker/data/household/household_event_type_repository.dart';
import 'package:pet_health_tracker/data/local/local_settings.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/custom_type_id.dart';
import 'package:pet_health_tracker/domain/event_type.dart';
import 'package:pet_health_tracker/domain/medical_event.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/test_database.dart';

final loggedAt = DateTime.utc(2026, 11, 14, 18);

/// Rules that let anyone read a household and nobody write to it.
const readOnlyRules = '''
service cloud.firestore {
  match /databases/{database}/documents {
    match /households/{h}/{document=**} {
      allow read: if true;
    }
  }
}
''';

/// Rules that let anyone read and write a household but not read its pets.
const petsUnreadableRules = '''
service cloud.firestore {
  match /databases/{database}/documents {
    match /households/{h}/{collection}/{id} {
      allow read: if collection != 'pets';
      allow write: if true;
    }
  }
}
''';

void main() {
  late FakeFirebaseFirestore firestore;
  late Database db;
  late DateTime now;
  late HouseholdEventTypeRepository types;
  late HouseholdEventRepository repo;

  /// A repository for [uid] in [householdId] whose events get [ids] in turn,
  /// or `event-1`, `event-2`, ….
  Future<HouseholdEventRepository> repoFor(
    String uid, {
    String householdId = 'h1',
    List<String>? ids,
  }) async {
    types = await HouseholdEventTypeRepository.open(firestore, householdId);
    var count = 0;
    final next = ids?.iterator;
    return HouseholdEventRepository(
      firestore,
      householdId,
      types,
      LocalSettings(db),
      uid,
      () => now,
      next == null ? () => 'event-${++count}' : () => (next..moveNext()).current,
    );
  }

  Future<void> addPet(String id, {bool archived = false}) =>
      firestore.doc('households/h1/pets/$id').set({
        'name': id,
        'species': 'dog',
        'archived': archived,
        'createdAt': Timestamp.fromDate(loggedAt),
      });

  Future<void> settle() => pumpEventQueue();

  setUp(() async {
    now = loggedAt;
    firestore = FakeFirebaseFirestore();
    db = await openTestDatabase();
    await addPet('max');
    await addPet('bella');
    repo = await repoFor('u1');
  });

  tearDown(() => db.close());

  Future<MedicalEvent> logSeizure({
    DateTime? at,
    String petId = 'max',
    HouseholdEventRepository? by,
  }) async {
    final event = await (by ?? repo).log(
      petId: petId,
      type: ExistingType('seizure'),
      occurredAt: at ?? now.subtract(const Duration(hours: 1)),
    );
    await settle();
    return event;
  }

  Future<Map<String, Object?>?> doc(String id) async =>
      (await firestore.doc('households/h1/events/$id').get()).data();

  Future<int> eventCount() async => (await firestore.collection('households/h1/events').get()).size;

  group('log', () {
    test('002-FR-006: writes the event with loggedBy the signed-in member and created and updated set to now', () async {
      final at = DateTime.utc(2026, 11, 14, 9, 30);
      final event = await repo.log(
        petId: 'max',
        type: ExistingType('seizure'),
        occurredAt: at,
        details: {'kind': 'grand_mal', 'duration': 150},
        note: '  After breakfast  ',
      );
      await settle();

      final expected = MedicalEvent(
        id: 'event-1',
        petId: 'max',
        typeId: 'seizure',
        occurredAt: at,
        details: const {'kind': 'grand_mal', 'duration': 150},
        note: 'After breakfast',
        createdAt: loggedAt,
        updatedAt: loggedAt,
        loggedBy: 'u1',
      );
      expect(event, expected);
      expect(await repo.watch('event-1').first, expected);
      expect(await doc('event-1'), {
        'petId': 'max',
        'typeId': 'seizure',
        'occurredAt': Timestamp.fromDate(at),
        'details': {'kind': 'grand_mal', 'duration': 150},
        'note': 'After breakfast',
        'createdAt': Timestamp.fromDate(loggedAt),
        'updatedAt': Timestamp.fromDate(loggedAt),
        'loggedBy': 'u1',
      });
    });

    test('an event at exactly now is accepted', () async {
      final event = await logSeizure(at: now);

      expect(await repo.watchForPet('max').first, [event]);
    });

    test('an event after now is refused and nothing is written', () async {
      await expectLater(
        logSeizure(at: now.add(const Duration(milliseconds: 1))),
        throwsArgumentError,
      );
      expect(await eventCount(), 0);
      expect(await repo.lastLoggedPetId(), isNull);
    });

    test('an archived pet is refused', () async {
      await addPet('max', archived: true);

      await expectLater(logSeizure(), throwsArgumentError);
      expect(await eventCount(), 0);
    });

    test("a detail that doesn't fit the type's questions is refused", () async {
      await expectLater(
        repo.log(
          petId: 'max',
          type: ExistingType('seizure'),
          occurredAt: now,
          details: {'colour': 'red'},
        ),
        throwsArgumentError,
      );
      await expectLater(
        repo.log(
          petId: 'max',
          type: NewTypeName('Ear shaking'),
          occurredAt: now,
          details: {'duration': 5},
        ),
        throwsArgumentError,
      );
      await settle();
      expect(await eventCount(), 0);
      expect(await firestore.collection('households/h1/eventTypes').get().then((s) => s.size), 0);
    });

    test('the note goes through validNote: empty becomes null, over 1000 is refused', () async {
      final blank = await repo.log(
        petId: 'max',
        type: ExistingType('sneezing'),
        occurredAt: now,
        note: '   ',
      );
      await settle();
      expect(blank.note, isNull);
      expect((await doc(blank.id))!['note'], isNull);

      await expectLater(
        repo.log(petId: 'max', type: ExistingType('sneezing'), occurredAt: now, note: 'a' * 1001),
        throwsArgumentError,
      );
      await settle();
      expect(await eventCount(), 1);
    });

    test('a new name is saved as a custom type with the event', () async {
      final event = await repo.log(petId: 'max', type: NewTypeName('Ear shaking'), occurredAt: now);
      await settle();

      expect(event.typeId, customTypeId('ear shaking'));
      expect(
        await types.byId(event.typeId),
        isA<EventType>().having((t) => t.name, 'name', 'Ear shaking'),
      );
    });

    test("sets the last logged pet for this household only, leaving 001's key alone", () async {
      expect(await repo.lastLoggedPetId(), isNull);

      await logSeizure(petId: 'bella');

      expect(await repo.lastLoggedPetId(), 'bella');
      expect(await LocalSettings(db).lastLoggedPetId('h2'), isNull);
      expect(
        await db.query('settings', where: 'key = ?', whereArgs: ['last_logged_pet_id']),
        isEmpty,
      );
    });

    test("a pet the phone can't read isn't refused as archived; the rules decide", () async {
      firestore = FakeFirebaseFirestore(securityRules: petsUnreadableRules);
      repo = await repoFor('u1');

      final event = await logSeizure();

      expect(await repo.watchForPet('max').first, [event]);
    });

    test('a refused log still returns the event, and the refusal is reported', () async {
      firestore = FakeFirebaseFirestore(securityRules: readOnlyRules);
      repo = await repoFor('u1');
      final reported = <FlutterErrorDetails>[];
      final previous = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = previous);

      final event = await repo.log(petId: 'max', type: ExistingType('seizure'), occurredAt: now);
      await settle();

      expect(event.loggedBy, 'u1');
      expect(reported, hasLength(1));
      expect(reported.single.exception, isA<StateError>());
    });
  });

  group('update', () {
    late MedicalEvent original;

    setUp(() async {
      original = await repo.log(
        petId: 'max',
        type: ExistingType('seizure'),
        occurredAt: DateTime.utc(2026, 11, 14, 9),
        details: {'kind': 'focal'},
        note: 'Short',
      );
      await settle();
      now = loggedAt.add(const Duration(hours: 2));
    });

    Future<void> update({
      HouseholdEventRepository? by,
      String petId = 'max',
      TypeChoice? type,
      Map<String, Object> details = const {},
      String? note,
    }) async {
      await (by ?? repo).update(
        original.id,
        petId: petId,
        type: type ?? ExistingType('seizure'),
        occurredAt: original.occurredAt,
        details: details,
        note: note,
      );
      await settle();
    }

    test(
      '002-FR-006: writes every field, editedBy and editedAt, keeping loggedBy and createdAt',
      () async {
        final other = await repoFor('u2');
        final at = DateTime.utc(2026, 11, 13, 22);
        await other.update(
          original.id,
          petId: 'bella',
          type: ExistingType('seizure'),
          occurredAt: at,
          details: const {'kind': 'grand_mal'},
          note: 'Long',
        );
        await settle();

        final shown = (await repo.watch(original.id).first)!;
        expect(
          shown,
          MedicalEvent(
            id: original.id,
            petId: 'bella',
            typeId: 'seizure',
            occurredAt: at,
            details: const {'kind': 'grand_mal'},
            note: 'Long',
            createdAt: loggedAt,
            updatedAt: now,
            loggedBy: 'u1',
            editedBy: 'u2',
            editedAt: shown.editedAt,
          ),
        );
        expect(shown.editedAt, isNotNull);
      },
    );

    test("editedAt is the server's time, not the editing phone's clock", () async {
      final before = DateTime.now().toUtc().subtract(const Duration(seconds: 1));
      now = DateTime.now().toUtc().add(const Duration(days: 1));

      await update(note: 'Clock runs fast');

      final editedAt = ((await doc(original.id))!['editedAt']! as Timestamp).toDate().toUtc();
      expect(editedAt.isBefore(now), isTrue);
      expect(editedAt.isAfter(before), isTrue);
    });

    test('a new name is saved as a custom type with the edit', () async {
      await update(type: NewTypeName('Ear shaking'));

      expect((await doc(original.id))!['typeId'], customTypeId('ear shaking'));
      expect((await types.byId(customTypeId('ear shaking'))).name, 'Ear shaking');
    });

    test('a time after now is refused', () async {
      await expectLater(
        repo.update(
          original.id,
          petId: 'max',
          type: ExistingType('seizure'),
          occurredAt: now.add(const Duration(seconds: 1)),
          details: const {},
        ),
        throwsArgumentError,
      );
    });

    test('moving the event to an archived pet is refused', () async {
      await addPet('bella', archived: true);

      await expectLater(update(petId: 'bella'), throwsArgumentError);
      expect((await doc(original.id))!['petId'], 'max');
    });

    test("an archived pet that is the event's current pet is allowed", () async {
      await addPet('max', archived: true);

      await update(note: 'Still Max');

      expect((await doc(original.id))!['note'], 'Still Max');
    });

    test('the note and details are checked as when logging', () async {
      await expectLater(update(details: {'colour': 'red'}), throwsArgumentError);
      await expectLater(update(note: 'a' * 1001), throwsArgumentError);
      expect((await doc(original.id))!['note'], 'Short');
    });

    test('002-EC-01: the last of two edits wins on both members\' phones', () async {
      final other = await repoFor('u2');

      await update(note: 'From u1');
      now = now.add(const Duration(minutes: 1));
      await update(by: other, note: 'From u2');

      for (final reader in [repo, other]) {
        final shown = (await reader.watch(original.id).first)!;
        expect(shown.note, 'From u2');
        expect(shown.editedBy, 'u2');
        expect(shown.editedAt, isNotNull);
      }
    });

    test('leaves the last logged pet alone', () async {
      await update(petId: 'bella');

      expect(await repo.lastLoggedPetId(), 'max');
    });
  });

  group('watchForPet', () {
    test("lists the pet's events newest first by when they happened", () async {
      final middle = await logSeizure(at: DateTime.utc(2026, 11, 10));
      final newest = await logSeizure(at: DateTime.utc(2026, 11, 12));
      final oldest = await logSeizure(at: DateTime.utc(2026, 11, 1));
      await logSeizure(petId: 'bella', at: DateTime.utc(2026, 11, 11));

      expect(await repo.watchForPet('max').first, [newest, middle, oldest]);
    });

    test(
      'events at the same moment are listed most recently logged first, then by id, last first',
      () async {
        repo = await repoFor('u1', ids: ['event-b', 'event-c', 'event-a', 'event-d']);
        final at = DateTime.utc(2026, 11, 10);
        final first = await logSeizure(at: at);
        now = now.add(const Duration(minutes: 1));
        final sameTime = [
          await logSeizure(at: at),
          await logSeizure(at: at),
          await logSeizure(at: at),
        ];

        expect(
          [for (final event in await repo.watchForPet('max').first) event.id],
          ['event-d', 'event-c', 'event-a', first.id],
        );
        expect(sameTime.map((event) => event.createdAt).toSet(), {now});
      },
    );

    test('002-FR-007: an event another member logs arrives without a refresh', () async {
      final other = await repoFor('u2');
      final seen = expectLater(
        repo.watchForPet('max').map((events) => [for (final e in events) e.loggedBy]),
        emitsThrough(['u2']),
      );

      await logSeizure(by: other);

      await seen;
    });

    test("another household's events are not listed", () async {
      await logSeizure(by: await repoFor('u1', householdId: 'h2'));

      expect(await repo.watchForPet('max').first, isEmpty);
    });
  });

  group('delete', () {
    test('removes the event, and watch emits null', () async {
      final event = await logSeizure();

      await repo.delete(event.id);
      await settle();

      expect(await repo.watch(event.id).first, isNull);
      expect(await eventCount(), 0);
    });
  });
}
