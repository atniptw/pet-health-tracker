import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/data/local/local_event_repository.dart';
import 'package:pet_health_tracker/data/local/local_event_type_repository.dart';
import 'package:pet_health_tracker/data/local/local_pet_repository.dart';
import 'package:pet_health_tracker/data/local/phone_records.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/domain/pet.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../support/test_database.dart';

final now = DateTime.utc(2026, 11, 14, 18);

void main() {
  late Database db;
  late LocalPetRepository pets;
  late LocalEventTypeRepository types;
  late LocalEventRepository events;
  late PhoneRecords phone;

  setUp(() async {
    db = await openTestDatabase();
    var count = 0;
    String nextId() => 'id-${++count}';
    pets = LocalPetRepository(db, () => now, nextId);
    types = await LocalEventTypeRepository.open(db, nextId);
    events = LocalEventRepository(db, types, () => now, nextId);
    phone = PhoneRecords(db, types);
  });

  tearDown(() => db.close());

  test('reads every pet, custom type and event, archived and removed ones included', () async {
    final max = await pets.add(name: 'Max', species: Species.dog);
    final event = await events.log(
      petId: max.id,
      type: NewTypeName('Ear shaking'),
      occurredAt: now,
      note: 'Left ear',
    );
    await types.remove(event.typeId);
    await pets.setArchived(max.id, true);

    final records = await phone.read();

    expect(records.pets, [max.copyWith(archived: true)]);
    expect(records.types, [await types.byId(event.typeId)]);
    expect(records.types.single.removed, isTrue);
    expect(records.events, [event]);
  });

  test('deletes what was read and keeps what was logged since', () async {
    final max = await pets.add(name: 'Max', species: Species.dog);
    await events.log(petId: max.id, type: NewTypeName('Ear shaking'), occurredAt: now);
    final records = await phone.read();
    final bella = await pets.add(name: 'Bella', species: Species.cat);
    final later = await events.log(
      petId: bella.id,
      type: NewTypeName('Tail chasing'),
      occurredAt: now,
    );

    await phone.delete(records);

    final left = await phone.read();
    expect(left.pets, [bella]);
    expect(left.types.map((type) => type.name), ['Tail chasing']);
    expect(left.events, [later]);
  });

  test(
    '002-EC-06: any is true with a pet, archived or not, and not with only a custom type',
    () async {
      expect(await phone.any(), isFalse);

      final max = await pets.add(name: 'Max', species: Species.dog);
      await events.log(petId: max.id, type: NewTypeName('Ear shaking'), occurredAt: now);
      expect(await phone.any(), isTrue);
      await pets.setArchived(max.id, true);
      expect(await phone.any(), isTrue);

      final all = await phone.read();
      await phone.delete((pets: all.pets, types: const [], events: all.events));
      expect((await phone.read()).types, hasLength(1));
      expect(await phone.any(), isFalse);
    },
  );

  test('a deleted custom type is new again when its name is typed', () async {
    final max = await pets.add(name: 'Max', species: Species.dog);
    await events.log(petId: max.id, type: NewTypeName('Ear shaking'), occurredAt: now);
    expect(types.match('ear shaking'), isNotNull);

    await phone.delete(await phone.read());

    expect(types.match('ear shaking'), isNull);
  });
}
