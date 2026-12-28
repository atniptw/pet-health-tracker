/// Households, pets and events as their Firestore documents (data-model.md).
library;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/household.dart';
import '../../domain/medical_event.dart';
import '../../domain/pet.dart';
import '../event_checks.dart';
import 'paths.dart';

Household householdFromDoc(DocumentSnapshot<Map<String, Object?>> doc) {
  final data = doc.data()!;
  return Household(
    id: doc.id,
    name: data[HouseholdFields.name]! as String,
    ownerId: data[HouseholdFields.ownerId]! as String,
  );
}

Map<String, Object?> petToDoc(Pet pet) => {
  PetFields.name: pet.name,
  PetFields.species: pet.species.id,
  PetFields.archived: pet.archived,
  PetFields.createdAt: Timestamp.fromDate(pet.createdAt),
};

Pet petFromDoc(DocumentSnapshot<Map<String, Object?>> doc) {
  final data = doc.data()!;
  return Pet(
    id: doc.id,
    name: data[PetFields.name]! as String,
    species: Species.fromId(data[PetFields.species]! as String),
    archived: data[PetFields.archived]! as bool,
    createdAt: _utc(data[PetFields.createdAt]),
  );
}

/// An event that hasn't been edited, as its member logs it.
Map<String, Object?> eventToDoc(MedicalEvent event) => {
  ...changeableEventFields(event.petId, event.typeId, (
    occurredAt: event.occurredAt,
    details: event.details,
    note: event.note,
  ), event.updatedAt),
  EventFields.createdAt: Timestamp.fromDate(event.createdAt),
  EventFields.loggedBy: event.loggedBy,
};

/// The fields logging sets and editing can change.
Map<String, Object?> changeableEventFields(
  String petId,
  String typeId,
  CheckedEvent checked,
  DateTime updatedAt,
) => {
  EventFields.petId: petId,
  EventFields.typeId: typeId,
  EventFields.occurredAt: Timestamp.fromDate(checked.occurredAt),
  EventFields.details: checked.details,
  EventFields.note: checked.note,
  EventFields.updatedAt: Timestamp.fromDate(updatedAt),
};

MedicalEvent eventFromDoc(DocumentSnapshot<Map<String, Object?>> doc) {
  final data = doc.data()!;
  return MedicalEvent(
    id: doc.id,
    petId: data[EventFields.petId]! as String,
    typeId: data[EventFields.typeId]! as String,
    occurredAt: _utc(data[EventFields.occurredAt]),
    details: (data[EventFields.details]! as Map<String, Object?>).cast<String, Object>(),
    note: data[EventFields.note] as String?,
    createdAt: _utc(data[EventFields.createdAt]),
    updatedAt: _utc(data[EventFields.updatedAt]),
    loggedBy: data[EventFields.loggedBy]! as String,
    editedBy: data[EventFields.editedBy] as String?,
    editedAt: data[EventFields.editedAt] == null ? null : _utc(data[EventFields.editedAt]),
  );
}

DateTime _utc(Object? timestamp) => (timestamp! as Timestamp).toDate().toUtc();
