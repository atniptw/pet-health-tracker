import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pet_health_tracker/app.dart';
import 'package:pet_health_tracker/data/local/local_event_repository.dart';
import 'package:pet_health_tracker/data/local/local_event_type_repository.dart';
import 'package:pet_health_tracker/data/local/local_pet_repository.dart';
import 'package:pet_health_tracker/data/local/local_settings.dart';
import 'package:pet_health_tracker/data/local/phone_records.dart';
import 'package:pet_health_tracker/data/repositories.dart';
import 'package:pet_health_tracker/ui/app_scope.dart';

import 'test_database.dart';

/// The local repositories on an in-memory database, for screen tests.
class TestApp {
  TestApp._(
    this.pets,
    this.eventTypes,
    this.events,
    this.clock, {
    required this.ids,
    required this.settings,
    required this.records,
  });

  final PetRepository pets;
  final EventTypeRepository eventTypes;
  final EventRepository events;

  /// The clock the repositories read, for screens that take one.
  final Clock clock;

  /// Makes the ids the repositories use.
  final IdGenerator ids;

  final LocalSettings settings;
  final PhoneRecords records;

  /// [child] in a [MaterialApp] inside an [AppScope] with these repositories.
  Widget wrap(Widget child) => _scope(MaterialApp(home: child));

  /// The whole [App] on these repositories, or with [pets] in place of its
  /// own.
  Widget whole({PetRepository? pets}) => _scope(App(clock: clock), pets: pets);

  Widget _scope(Widget child, {PetRepository? pets}) =>
      AppScope(pets: pets ?? this.pets, eventTypes: eventTypes, events: events, child: child);
}

/// Opens a [TestApp] whose clock always reads [now] (default 2026-11-14 12:00
/// local) and whose ids come from [ids] (default `id-1`, `id-2`, …); the
/// database closes when the test ends.
Future<TestApp> openTestApp({DateTime? now, IdGenerator? ids}) async {
  final db = await openTestDatabase();
  addTearDown(db.close);
  final time = now ?? DateTime(2026, 11, 14, 12);
  DateTime clock() => time;
  var count = 0;
  String counting() => 'id-${++count}';
  final newId = ids ?? counting;
  final eventTypes = await LocalEventTypeRepository.open(db, newId);
  return TestApp._(
    LocalPetRepository(db, clock, newId),
    eventTypes,
    LocalEventRepository(db, eventTypes, clock, newId),
    clock,
    ids: newId,
    settings: LocalSettings(db),
    records: PhoneRecords(db, eventTypes),
  );
}
