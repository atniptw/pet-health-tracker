import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/local/local_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/test_database.dart';

Future<Map<String, Object?>> settingsRows(Database db) async {
  final rows = await db.query('settings', orderBy: 'key');
  return {for (final r in rows) r['key'] as String: r['value']};
}

void main() {
  late Database db;
  late LocalSettings settings;

  setUp(() async {
    db = await openTestDatabase();
    settings = LocalSettings(db);
  });

  tearDown(() => db.close());

  group('current household', () {
    test('is null before one is set', () async {
      expect(await settings.currentHouseholdId(), isNull);
    });

    test('reads back the last one set, under current_household_id', () async {
      await settings.setCurrentHouseholdId('h1');
      await settings.setCurrentHouseholdId('h2');

      expect(await settings.currentHouseholdId(), 'h2');
      expect(await settingsRows(db), {'current_household_id': 'h2'});
    });
  });

  group('last logged pet per household', () {
    test('is null for a household with none set', () async {
      await settings.setLastLoggedPetId('h1', 'p1');

      expect(await settings.lastLoggedPetId('h2'), isNull);
    });

    test('keeps each household its own pet, under last_logged_pet_id:{householdId}', () async {
      await settings.setLastLoggedPetId('h1', 'p1');
      await settings.setLastLoggedPetId('h2', 'p2');
      await settings.setLastLoggedPetId('h1', 'p3');

      expect(await settings.lastLoggedPetId('h1'), 'p3');
      expect(await settings.lastLoggedPetId('h2'), 'p2');
      expect(await settingsRows(db), {
        'last_logged_pet_id:h1': 'p3',
        'last_logged_pet_id:h2': 'p2',
      });
    });

    test("leaves 001's last_logged_pet_id key unchanged", () async {
      await db.insert('settings', {'key': 'last_logged_pet_id', 'value': 'phone-pet'});

      await settings.setLastLoggedPetId('h1', 'p1');

      expect(await settingsRows(db), {
        'last_logged_pet_id': 'phone-pet',
        'last_logged_pet_id:h1': 'p1',
      });
    });
  });

  group('household being moved into', () {
    test('is null when no move has started', () async {
      expect(await settings.movingToHousehold(), isNull);
    });

    test('reads back the household set, under moving_to_household', () async {
      await settings.setMovingToHousehold('h1');

      expect(await settings.movingToHousehold(), 'h1');
      expect(await settingsRows(db), {'moving_to_household': 'h1'});
    });

    test('is null again once the move has finished', () async {
      await settings.setMovingToHousehold('h1');
      await settings.setCurrentHouseholdId('h1');

      await settings.clearMovingToHousehold();

      expect(await settings.movingToHousehold(), isNull);
      expect(await settingsRows(db), {'current_household_id': 'h1'});
    });

    test('keeps the matched pets of the move, under moving_same_pets', () async {
      await settings.setMovingToHousehold('h1', samePets: {'phone-max': 'home-max'});

      expect(await settings.movingSamePets(), {'phone-max': 'home-max'});
      expect(await settingsRows(db), {
        'moving_to_household': 'h1',
        'moving_same_pets': '{"phone-max":"home-max"}',
      });
    });

    test('has no matched pets when none are set', () async {
      await settings.setMovingToHousehold('h1');

      expect(await settings.movingSamePets(), isEmpty);
    });

    test('forgets the matched pets when another move starts or the move finishes', () async {
      await settings.setMovingToHousehold('h1', samePets: {'phone-max': 'home-max'});
      await settings.setMovingToHousehold('h2');
      expect(await settings.movingSamePets(), isEmpty);

      await settings.setMovingToHousehold('h1', samePets: {'phone-max': 'home-max'});
      await settings.clearMovingToHousehold();
      expect(await settingsRows(db), isEmpty);
    });
  });
}
