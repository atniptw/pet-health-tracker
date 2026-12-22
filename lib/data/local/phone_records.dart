import 'package:sqflite/sqflite.dart';

import '../../domain/event_type.dart';
import '../../domain/medical_event.dart';
import '../../domain/pet.dart';
import 'local_event_type_repository.dart';
import 'rows.dart';

/// Pets, custom types (removed ones included) and events read from the phone.
typedef RecordSet = ({List<Pet> pets, List<EventType> types, List<MedicalEvent> events});

/// Everything logged on the phone, read and deleted as a whole when it moves
/// into a household (research §4).
class PhoneRecords {
  PhoneRecords(this._db, this._types);

  final Database _db;
  final LocalEventTypeRepository _types;

  Future<RecordSet> read() => _db.transaction(
    (txn) async => (
      pets: (await txn.query('pets')).map(petFromRow).toList(),
      types: (await txn.query('event_types')).map(eventTypeFromRow).toList(),
      events: (await txn.query('events')).map(eventFromRow).toList(),
    ),
  );

  /// Whether there are pets or events on the phone. Every event has a pet.
  Future<bool> any() async => (await _db.query('pets', limit: 1)).isNotEmpty;

  /// Deletes exactly [records] in one transaction, keeping anything logged
  /// since they were read.
  Future<void> delete(RecordSet records) async {
    await _db.transaction((txn) async {
      final batch = txn.batch();
      void deleteAll(String table, Iterable<String> ids) {
        for (final id in ids) {
          batch.delete(table, where: 'id = ?', whereArgs: [id]);
        }
      }

      deleteAll('events', records.events.map((event) => event.id));
      deleteAll('pets', records.pets.map((pet) => pet.id));
      deleteAll('event_types', records.types.map((type) => type.id));
      await batch.commit(noResult: true);
    });
    await _types.notifyChanged();
  }
}
