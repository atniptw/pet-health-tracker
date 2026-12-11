/// Document paths and field names of the Firestore layout (data-model.md).
library;

String personPath(String uid) => 'people/$uid';

String householdPath(String householdId) => 'households/$householdId';

String membersPath(String householdId) => '${householdPath(householdId)}/members';

String namesPath(String householdId) => '${householdPath(householdId)}/names';

String invitesPath(String householdId) => '${householdPath(householdId)}/invites';

String petsPath(String householdId) => '${householdPath(householdId)}/pets';

String eventTypesPath(String householdId) => '${householdPath(householdId)}/eventTypes';

String eventsPath(String householdId) => '${householdPath(householdId)}/events';

/// `people/{uid}`.
abstract final class PersonFields {
  static const displayName = 'displayName';
  static const households = 'households';
}

/// `households/{householdId}`.
abstract final class HouseholdFields {
  static const name = 'name';
  static const ownerId = 'ownerId';
  static const createdAt = 'createdAt';
}

/// `households/{h}/members/{uid}`.
abstract final class MemberFields {
  static const role = 'role';
  static const joinedAt = 'joinedAt';
  static const inviteId = 'inviteId';
}

/// `households/{h}/names/{uid}`.
abstract final class NameFields {
  static const displayName = 'displayName';
}

/// `households/{h}/invites/{token}`.
abstract final class InviteFields {
  static const createdBy = 'createdBy';
  static const createdAt = 'createdAt';
  static const status = 'status';
  static const usedBy = 'usedBy';
}

/// `households/{h}/pets/{petId}`.
abstract final class PetFields {
  static const name = 'name';
  static const species = 'species';
  static const archived = 'archived';
  static const createdAt = 'createdAt';
}

/// `households/{h}/eventTypes/{typeId}`.
abstract final class EventTypeFields {
  static const name = 'name';
  static const matchKey = 'matchKey';
  static const removed = 'removed';
}

/// `households/{h}/events/{eventId}`.
abstract final class EventFields {
  static const petId = 'petId';
  static const typeId = 'typeId';
  static const occurredAt = 'occurredAt';
  static const details = 'details';
  static const note = 'note';
  static const createdAt = 'createdAt';
  static const updatedAt = 'updatedAt';
  static const loggedBy = 'loggedBy';
  static const editedBy = 'editedBy';
  static const editedAt = 'editedAt';
}
