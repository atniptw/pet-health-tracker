import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/household/household_pet_repository.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/pet.dart';

/// 2026-11-14 12:00 in America/Chicago, where the tests run.
final now = DateTime(2026, 11, 14, 12);

List<String> names(List<Pet> pets) => [for (final pet in pets) pet.name];

/// Rules that let anyone read a household's pets and nobody write them.
const readOnlyRules = '''
service cloud.firestore {
  match /databases/{database}/documents {
    match /households/{h}/pets/{petId} {
      allow read: if true;
    }
  }
}
''';

void main() {
  late FakeFirebaseFirestore firestore;
  late HouseholdPetRepository repo;

  HouseholdPetRepository repoFor(String householdId, {IdGenerator? ids}) {
    var id = 0;
    return HouseholdPetRepository(firestore, householdId, () => now, ids ?? () => 'pet-${++id}');
  }

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repo = repoFor('h1');
  });

  group('add', () {
    test('adds an active pet with a new id, the trimmed name and its species', () async {
      final pet = await repo.add(name: '  Biscuit ', species: Species.dog);

      expect(pet, Pet(id: 'pet-1', name: 'Biscuit', species: Species.dog, createdAt: now.toUtc()));
      expect(await repo.watch('pet-1').first, pet);
    });

    test("writes 001's fields to households/{h}/pets/{petId}", () async {
      await repo.add(name: 'Biscuit', species: Species.dog);

      final doc = await firestore.doc('households/h1/pets/pet-1').get();
      expect(doc.data(), {
        'name': 'Biscuit',
        'species': 'dog',
        'archived': false,
        'createdAt': Timestamp.fromDate(now),
      });
    });

    test('createdAt is the clock time in UTC, read back as the same instant', () async {
      await repo.add(name: 'Biscuit', species: Species.dog);

      final read = (await repo.watch('pet-1').first)!;
      expect(read.createdAt, DateTime.utc(2026, 11, 14, 18));
      expect(read.createdAt.isUtc, isTrue);
    });

    test('a name empty after trimming or over 40 characters is refused', () async {
      expect(() => repo.add(name: '   ', species: Species.cat), throwsArgumentError);
      expect(() => repo.add(name: 'a' * 41, species: Species.cat), throwsArgumentError);
      expect(await repo.watchActive().first, isEmpty);
    });

    test('the refusal does not repeat the typed name', () async {
      final typed = 'Mister Whiskers ' * 3;
      await expectLater(
        repo.add(name: typed, species: Species.cat),
        throwsA(
          isA<ArgumentError>().having((e) => e.toString(), 'message', isNot(contains('Whiskers'))),
        ),
      );
    });
  });

  group('update', () {
    test('changes the name and species, trimmed, keeping the id', () async {
      final added = await repo.add(name: 'Biscuit', species: Species.dog);

      await repo.update('pet-1', name: ' Mochi  ', species: Species.cat);

      expect(await repo.watch('pet-1').first, added.copyWith(name: 'Mochi', species: Species.cat));
    });

    test(
      'a name empty after trimming or over 40 characters is refused and nothing changes',
      () async {
        await repo.add(name: 'Biscuit', species: Species.dog);

        expect(() => repo.update('pet-1', name: '', species: Species.cat), throwsArgumentError);
        expect(
          () => repo.update('pet-1', name: 'a' * 41, species: Species.cat),
          throwsArgumentError,
        );
        final pet = (await repo.watch('pet-1').first)!;
        expect(pet.name, 'Biscuit');
        expect(pet.species, Species.dog);
      },
    );
  });

  group('setArchived', () {
    test('archiving moves a pet to the archived list, restoring moves it back', () async {
      await repo.add(name: 'Biscuit', species: Species.dog);

      await repo.setArchived('pet-1', true);
      expect(await repo.watchActive().first, isEmpty);
      expect(names(await repo.watchArchived().first), ['Biscuit']);
      expect((await repo.watch('pet-1').first)!.archived, isTrue);

      await repo.setArchived('pet-1', false);
      expect(names(await repo.watchActive().first), ['Biscuit']);
      expect(await repo.watchArchived().first, isEmpty);
      expect((await repo.watch('pet-1').first)!.archived, isFalse);
    });

    test('002-EC-03: a pet archived by one member is archived for another', () async {
      await repo.add(name: 'Biscuit', species: Species.dog);
      final other = repoFor('h1');
      final seenActive = expectLater(other.watchActive().map(names), emitsThrough(isEmpty));
      final seenArchived = expectLater(other.watchArchived().map(names), emitsThrough(['Biscuit']));

      await repo.setArchived('pet-1', true);

      await seenActive;
      await seenArchived;
    });
  });

  group('lists', () {
    test('active and archived pets are each listed by name, ignoring case', () async {
      for (final name in ['mochi', 'Biscuit', 'Ziggy', 'apple', 'Élan', 'élan']) {
        await repo.add(name: name, species: Species.cat);
      }
      await repo.setArchived('pet-3', true);
      await repo.setArchived('pet-4', true);

      expect(names(await repo.watchActive().first), ['Biscuit', 'mochi', 'Élan', 'élan']);
      expect(names(await repo.watchArchived().first), ['apple', 'Ziggy']);
    });

    test('pets with the same name are listed by id', () async {
      final ids = ['pet-c', 'pet-a', 'pet-b'].iterator;
      repo = repoFor('h1', ids: () => (ids..moveNext()).current);
      await repo.add(name: 'max', species: Species.dog);
      await repo.add(name: 'Max', species: Species.cat);
      await repo.add(name: 'Max', species: Species.other);

      final active = await repo.watchActive().first;

      expect([for (final pet in active) pet.id], ['pet-a', 'pet-b', 'pet-c']);
    });

    test('watch of an unknown id emits null', () async {
      expect(await repo.watch('nobody').first, isNull);
    });

    test("another household's pets are not listed", () async {
      await repoFor('h2').add(name: 'Rex', species: Species.dog);

      expect(await repo.watchActive().first, isEmpty);
      expect(await repo.watch('pet-1').first, isNull);
    });
  });

  group('streams', () {
    test('a pet added by another member arrives on watchActive', () async {
      final seen = expectLater(repo.watchActive().map(names), emitsThrough(['Rex']));

      await repoFor('h1').add(name: 'Rex', species: Species.dog);

      await seen;
    });

    test('a change written by another member arrives on watch', () async {
      await repo.add(name: 'Rex', species: Species.dog);
      final seen = expectLater(repo.watch('pet-1').map((pet) => pet?.name), emitsThrough('Max'));

      await repoFor('h1').update('pet-1', name: 'Max', species: Species.dog);

      await seen;
    });
  });

  group('a write the rules refuse', () {
    late List<FlutterErrorDetails> reported;

    setUp(() {
      firestore = FakeFirebaseFirestore(securityRules: readOnlyRules);
      repo = repoFor('h1');
      reported = [];
      final previous = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = previous);
    });

    Future<void> settle() => Future<void>.delayed(Duration.zero);

    void expectReportedWithout(String name) {
      expect(reported, hasLength(1));
      expect(reported.single.exception, isA<StateError>());
      expect(reported.single.toString(), isNot(contains(name)));
    }

    test('add still returns the pet, and the refusal is reported without the name', () async {
      final pet = await repo.add(name: 'Biscuit', species: Species.dog);
      await settle();

      expect(pet.name, 'Biscuit');
      expectReportedWithout('Biscuit');
    });

    test('update does not throw, and the refusal is reported without the name', () async {
      await repo.update('pet-1', name: 'Biscuit', species: Species.dog);
      await settle();

      expectReportedWithout('Biscuit');
    });

    test('setArchived does not throw, and the refusal is reported', () async {
      await repo.setArchived('pet-1', true);
      await settle();

      expect(reported, hasLength(1));
      expect(reported.single.exception, isA<StateError>());
    });
  });
}
