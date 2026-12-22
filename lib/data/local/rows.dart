/// Reads the rows of the app database's tables (001 data-model.md).
library;

import 'dart:convert';

import '../../domain/event_type.dart';
import '../../domain/medical_event.dart';
import '../../domain/pet.dart';

Pet petFromRow(Map<String, Object?> row) => Pet(
  id: row['id']! as String,
  name: row['name']! as String,
  species: Species.fromId(row['species']! as String),
  archived: row['archived'] == 1,
  createdAt: _utc(row['created_at']),
);

/// A custom type; built-in types aren't stored.
EventType eventTypeFromRow(Map<String, Object?> row) => EventType(
  id: row['id']! as String,
  name: row['name']! as String,
  builtIn: false,
  removed: row['removed'] == 1,
);

MedicalEvent eventFromRow(Map<String, Object?> row) => MedicalEvent(
  id: row['id']! as String,
  petId: row['pet_id']! as String,
  typeId: row['type_id']! as String,
  occurredAt: _utc(row['occurred_at']),
  details: (jsonDecode(row['details']! as String) as Map<String, dynamic>).cast<String, Object>(),
  note: row['note'] as String?,
  createdAt: _utc(row['created_at']),
  updatedAt: _utc(row['updated_at']),
);

DateTime _utc(Object? millis) => DateTime.fromMillisecondsSinceEpoch(millis! as int, isUtc: true);
