import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/household/household_event_type_repository.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/built_in_event_types.dart';
import 'package:pet_health_tracker/domain/custom_type_id.dart';
import 'package:pet_health_tracker/domain/event_type.dart';

List<String> names(List<EventType> types) => [for (final type in types) type.name];

final builtInNames = names(builtInEventTypes);

final earShaking = customTypeId('ear shaking');

/// Rules that let anyone read a household's types and nobody write them.
const readOnlyRules = '''
service cloud.firestore {
  match /databases/{database}/documents {
    match /households/{h}/eventTypes/{typeId} {
      allow read: if true;
    }
  }
}
''';

void main() {
  late FakeFirebaseFirestore firestore;
  late HouseholdEventTypeRepository repo;

  Future<HouseholdEventTypeRepository> open([String householdId = 'h1']) =>
      HouseholdEventTypeRepository.open(firestore, householdId);

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    repo = await open();
  });

  /// Resolves [choice] into a batch of its own and commits it.
  Future<String> save(TypeChoice choice, [HouseholdEventTypeRepository? on]) async {
    final batch = firestore.batch();
    final id = await (on ?? repo).resolveForSave(batch, choice);
    await batch.commit();
    return id;
  }

  Future<Map<String, Object?>?> doc(String id) async =>
      (await firestore.doc('households/h1/eventTypes/$id').get()).data();

  Future<int> typeCount() async =>
      (await firestore.collection('households/h1/eventTypes').get()).size;

  group('resolveForSave', () {
    test('an existing type returns its id and writes nothing', () async {
      expect(await save(ExistingType('seizure')), 'seizure');
      expect(await typeCount(), 0);
    });

    test("a new name is saved as a custom type with the match key's id, keeping the caregiver's capitalization", () async {
      final id = await save(NewTypeName('  Ear   SHAKING '));

      expect(id, earShaking);
      expect(await doc(id), {'name': 'Ear SHAKING', 'matchKey': 'ear shaking', 'removed': false});
      expect(await repo.byId(id), EventType(id: earShaking, name: 'Ear SHAKING', builtIn: false));
    });

    test('"vomiting" is the built-in Vomiting and saves nothing', () async {
      expect(await save(NewTypeName('vomiting')), 'vomiting');
      expect(await typeCount(), 0);
    });

    test('a name matching a known custom type uses it, keeping its name', () async {
      await save(NewTypeName('Ear shaking'));
      await repo.watchCustom().first;

      expect(await save(NewTypeName('  ear   SHAKING ')), earShaking);
      expect(await typeCount(), 1);
      expect((await doc(earShaking))!['name'], 'Ear shaking');
    });

    test('typing a removed type again un-removes it with the same id', () async {
      await save(NewTypeName('Ear shaking'));
      await repo.remove(earShaking);
      await repo.watchCustom().first;

      expect(await save(NewTypeName('ear shaking')), earShaking);
      expect((await doc(earShaking))!['removed'], false);
      expect(names(await repo.watchCustom().first), ['Ear shaking']);
    });

    test('a name empty after collapsing or over 40 characters is refused', () async {
      await expectLater(save(NewTypeName('   ')), throwsArgumentError);
      await expectLater(save(NewTypeName('a' * 41)), throwsArgumentError);
      expect(await typeCount(), 0);
    });

    test('002-EC-04: two members typing the same new name write one type', () async {
      final other = await open();

      expect(await save(NewTypeName('Ear shaking')), earShaking);
      expect(await save(NewTypeName('ear  shaking'), other), earShaking);

      expect(await typeCount(), 1);
      expect(names(await repo.watchCustom().first), hasLength(1));
    });
  });

  group('match', () {
    test('"vomiting" matches the built-in Vomiting', () {
      expect(repo.match('vomiting'), builtInEventTypes.first);
    });

    test('a custom type loaded at open matches', () async {
      await save(NewTypeName('Ear shaking'));
      final opened = await open();

      expect(
        opened.match('  Ear   SHAKING '),
        EventType(id: earShaking, name: 'Ear shaking', builtIn: false),
      );
    });

    test('a custom type another member adds matches once the lists have seen it', () async {
      await save(NewTypeName('Zoomies'), await open());
      expect(repo.match('zoomies'), isNull);

      await repo.watchOffered().first;

      expect(repo.match('zoomies')?.name, 'Zoomies');
    });

    test('a removed custom type still matches', () async {
      await save(NewTypeName('Ear shaking'));
      await repo.remove(earShaking);
      await repo.watchCustom().first;

      expect(repo.match('EAR SHAKING')?.removed, isTrue);
    });

    test('a new name matches nothing', () {
      expect(repo.match('Ear shaking'), isNull);
    });
  });

  group('byId', () {
    test('returns a built-in type', () async {
      expect(await repo.byId('seizure'), builtInEventTypes[2]);
    });

    test('returns a removed custom type, so past events still have a name', () async {
      await save(NewTypeName('Ear shaking'));
      await repo.remove(earShaking);

      expect(
        await repo.byId(earShaking),
        EventType(id: earShaking, name: 'Ear shaking', builtIn: false, removed: true),
      );
    });

    test('a custom type already loaded is answered without reading it again', () async {
      await save(NewTypeName('Ear shaking'));
      await repo.watchCustom().first;
      await firestore.doc('households/h1/eventTypes/$earShaking').delete();

      expect((await repo.byId(earShaking)).name, 'Ear shaking');
    });

    test('throws StateError for an unknown id', () async {
      await expectLater(repo.byId('nothing'), throwsStateError);
    });
  });

  group('questionsFor', () {
    test('an existing type gives its questions', () async {
      expect(await repo.questionsFor(ExistingType('seizure')), builtInEventTypes[2].questions);
    });

    test('a typed name gives the questions of the type it matches', () async {
      expect(await repo.questionsFor(NewTypeName('  SEIZURE ')), builtInEventTypes[2].questions);
    });

    test('a typed name matching no type gives none', () async {
      expect(await repo.questionsFor(NewTypeName('Ear shaking')), isEmpty);
    });
  });

  group('remove', () {
    test(
      '002-EC-04: a type one member removes is removed for another, and byId still finds it',
      () async {
        await save(NewTypeName('Ear shaking'));
        final other = await open();
        final seen = expectLater(other.watchCustom().map(names), emitsThrough(isEmpty));

        await repo.remove(earShaking);

        await seen;
        expect(names(await other.watchOffered().first), builtInNames);
        expect((await other.byId(earShaking)).name, 'Ear shaking');
      },
    );

    test('a refused remove is reported as a failed save', () async {
      firestore = FakeFirebaseFirestore(securityRules: readOnlyRules);
      repo = await open();
      final reported = <FlutterErrorDetails>[];
      final previous = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = previous);

      await repo.remove(earShaking);
      await Future<void>.delayed(Duration.zero);

      expect(reported, hasLength(1));
      expect(reported.single.exception, isA<StateError>());
    });
  });

  group('lists', () {
    test('offered lists the built-ins in their order, then custom types not removed, by name ignoring case', () async {
      for (final name in ['Zoomies', 'apple', 'Bark', 'hiccups']) {
        await save(NewTypeName(name));
      }
      await repo.remove(customTypeId('hiccups'));

      expect(names(await repo.watchOffered().first), [...builtInNames, 'apple', 'Bark', 'Zoomies']);
      expect(names(await repo.watchCustom().first), ['apple', 'Bark', 'Zoomies']);
    });

    test("another household's types are not listed", () async {
      await save(NewTypeName('Zoomies'), await open('h2'));

      expect(await repo.watchCustom().first, isEmpty);
    });

    test('a type another member adds arrives on watchOffered', () async {
      final seen = expectLater(
        repo.watchOffered().map(names),
        emitsThrough([...builtInNames, 'Zoomies']),
      );

      await save(NewTypeName('Zoomies'), await open());

      await seen;
    });
  });
}
