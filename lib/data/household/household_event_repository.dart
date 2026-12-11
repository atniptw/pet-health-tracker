import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/medical_event.dart';
import '../event_checks.dart';
import '../local/local_settings.dart';
import '../repositories.dart';
import 'household_event_type_repository.dart';
import 'paths.dart';
import 'queued_write.dart';

/// [EventRepository] on one household's `events` in Firestore, for the
/// signed-in member [_uid]. Writes return once queued (research §11), and
/// other members' events arrive on the streams (FR-007).
class HouseholdEventRepository implements EventRepository {
  HouseholdEventRepository(
    FirebaseFirestore firestore,
    this._householdId,
    this._types,
    this._settings,
    this._uid,
    this._clock,
    this._ids,
  ) : _firestore = firestore,
      _events = firestore.collection(eventsPath(_householdId)),
      _pets = firestore.collection(petsPath(_householdId));

  final FirebaseFirestore _firestore;
  final String _householdId;
  final HouseholdEventTypeRepository _types;
  final LocalSettings _settings;
  final String _uid;
  final Clock _clock;
  final IdGenerator _ids;
  final CollectionReference<Map<String, Object?>> _events;
  final CollectionReference<Map<String, Object?>> _pets;

  /// Newest first by when they happened; events at the same moment most
  /// recently logged first, then by id, so they keep their places (D-004).
  @override
  Stream<List<MedicalEvent>> watchForPet(String petId) => _events
      .where(EventFields.petId, isEqualTo: petId)
      .snapshots()
      .map((snapshot) => snapshot.docs.map(_fromDoc).toList()..sort(_newestFirst));

  @override
  Stream<MedicalEvent?> watch(String id) =>
      _events.doc(id).snapshots().map((doc) => doc.exists ? _fromDoc(doc) : null);

  @override
  Future<MedicalEvent> log({
    required String petId,
    required TypeChoice type,
    required DateTime occurredAt,
    Map<String, Object> details = const {},
    String? note,
  }) async {
    final now = _clock().toUtc();
    final checked = await checkedEvent(_types, type, occurredAt, details, note, now);
    await _checkPetActive(petId);
    final batch = _firestore.batch();
    final typeId = await _types.resolveForSave(batch, type);
    final event = MedicalEvent(
      id: _ids(),
      petId: petId,
      typeId: typeId,
      occurredAt: checked.occurredAt,
      details: checked.details,
      note: checked.note,
      createdAt: now,
      updatedAt: now,
      loggedBy: _uid,
    );
    batch.set(_events.doc(event.id), {
      ..._fields(petId, typeId, checked, now),
      EventFields.createdAt: Timestamp.fromDate(now),
      EventFields.loggedBy: _uid,
    });
    await _settings.setLastLoggedPetId(_householdId, petId);
    queueWrite('Logging an event', batch.commit);
    return event;
  }

  @override
  Future<void> update(
    String id, {
    required String petId,
    required TypeChoice type,
    required DateTime occurredAt,
    required Map<String, Object> details,
    String? note,
  }) async {
    final now = _clock().toUtc();
    final checked = await checkedEvent(_types, type, occurredAt, details, note, now);
    final current = await _cached(_events.doc(id));
    if (current?[EventFields.petId] != petId) await _checkPetActive(petId);
    final batch = _firestore.batch();
    final typeId = await _types.resolveForSave(batch, type);
    batch.update(_events.doc(id), {
      ..._fields(petId, typeId, checked, now),
      EventFields.editedBy: _uid,
      EventFields.editedAt: FieldValue.serverTimestamp(),
    });
    queueWrite('Changing an event', batch.commit);
  }

  @override
  Future<void> delete(String id) async {
    queueWrite('Deleting an event', () => _events.doc(id).delete());
  }

  @override
  Future<String?> lastLoggedPetId() => _settings.lastLoggedPetId(_householdId);

  Future<void> _checkPetActive(String petId) async {
    final pet = await _cached(_pets.doc(petId));
    if (pet?[PetFields.archived] == true) {
      throw ArgumentError('The pet is archived', 'petId');
    }
  }

  /// [doc] as the phone has it, so a save never waits for the server; null
  /// when the phone doesn't have it or can't read it, leaving the rules to
  /// decide.
  static Future<Map<String, Object?>?> _cached(DocumentReference<Map<String, Object?>> doc) async {
    try {
      return (await doc.get(const GetOptions(source: Source.cache))).data();
    } on Exception {
      return null;
    }
  }

  static Map<String, Object?> _fields(
    String petId,
    String typeId,
    CheckedEvent checked,
    DateTime now,
  ) => {
    EventFields.petId: petId,
    EventFields.typeId: typeId,
    EventFields.occurredAt: Timestamp.fromDate(checked.occurredAt),
    EventFields.details: checked.details,
    EventFields.note: checked.note,
    EventFields.updatedAt: Timestamp.fromDate(now),
  };

  static int _newestFirst(MedicalEvent a, MedicalEvent b) {
    final byTime = b.occurredAt.compareTo(a.occurredAt);
    if (byTime != 0) return byTime;
    final byLogged = b.createdAt.compareTo(a.createdAt);
    return byLogged != 0 ? byLogged : b.id.compareTo(a.id);
  }

  static MedicalEvent _fromDoc(DocumentSnapshot<Map<String, Object?>> doc) {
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

  static DateTime _utc(Object? timestamp) => (timestamp! as Timestamp).toDate().toUtc();
}
