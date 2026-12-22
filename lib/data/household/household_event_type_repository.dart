import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/built_in_event_types.dart';
import '../../domain/custom_type_id.dart';
import '../../domain/event_type.dart';
import '../repositories.dart';
import '../type_matching.dart' as types;
import 'paths.dart';
import 'queued_write.dart';

/// [EventTypeRepository] on one household's `eventTypes` in Firestore:
/// built-in types from code, custom types with ids from their match keys
/// (research §5), kept in memory from the last load or list so [match]
/// answers synchronously.
class HouseholdEventTypeRepository implements EventTypeRepository {
  HouseholdEventTypeRepository._(this._types);

  /// Opens the repository with the custom types already loaded from [source].
  static Future<HouseholdEventTypeRepository> open(
    FirebaseFirestore firestore,
    String householdId, {
    Source source = Source.serverAndCache,
  }) async {
    final repo = HouseholdEventTypeRepository._(firestore.collection(eventTypesPath(householdId)));
    repo._keep(await repo._types.get(GetOptions(source: source)));
    return repo;
  }

  final CollectionReference<Map<String, Object?>> _types;

  /// Every custom type, removed or not, by name.
  List<EventType> _custom = const [];

  @override
  Stream<List<EventType>> watchOffered() => _watchAll().map(types.offeredTypes);

  @override
  Stream<List<EventType>> watchCustom() => _watchAll().map(types.shownCustom);

  @override
  Future<EventType> byId(String id) async {
    final known = types.builtInTypeWithId(id) ?? _custom.where((type) => type.id == id).firstOrNull;
    if (known != null) return known;
    final doc = await _types.doc(id).get();
    if (!doc.exists) throw StateError('No event type with this id');
    return _fromDoc(doc);
  }

  @override
  EventType? match(String typed) => types.typeMatching(typed, _custom);

  @override
  Future<void> remove(String customId) async {
    queueWrite(
      'Removing an event type',
      () => _types.doc(customId).update({EventTypeFields.removed: true}),
    );
  }

  /// The id of the type [choice] names, adding its write to [batch]: a typed
  /// name matching a type (001 research §7) uses it, un-removing a removed custom
  /// type; any other name is set as a new custom type, whose id is the same
  /// for every member who types it.
  ///
  /// Throws [ArgumentError] for a new name [validTypeName] refuses.
  Future<String> resolveForSave(WriteBatch batch, TypeChoice choice) async {
    switch (choice) {
      case ExistingType(:final typeId):
        return typeId;
      case NewTypeName(:final name):
        return _resolveName(batch, name);
    }
  }

  /// The detail questions of the type [choice] names.
  Future<List<DetailQuestion>> questionsFor(TypeChoice choice) => types.questionsFor(this, choice);

  /// The id [phoneType], a custom type from the phone, has here, adding its
  /// write to [batch]: as typing its name would, except that a removed type
  /// leaves a matching one as it is, and is added as removed when there is
  /// none (research §4).
  String resolveMoved(WriteBatch batch, EventType phoneType) =>
      _resolveName(batch, phoneType.name, removed: phoneType.removed);

  String _resolveName(WriteBatch batch, String typed, {bool removed = false}) {
    final name = validTypeName(typed);
    final key = matchKey(name);
    final builtIn = types.typeWithKey(builtInEventTypes, key);
    if (builtIn != null) return builtIn.id;
    final id = customTypeId(key);
    final known = types.typeWithKey(_custom, key);
    if (known == null) {
      batch.set(_types.doc(id), {
        EventTypeFields.name: name,
        EventTypeFields.matchKey: key,
        EventTypeFields.removed: removed,
      });
    } else if (known.removed && !removed) {
      batch.update(_types.doc(id), {EventTypeFields.removed: false});
    }
    return id;
  }

  /// Every custom type as it changes, kept for [match].
  Stream<List<EventType>> _watchAll() => _types.snapshots().map(_keep);

  List<EventType> _keep(QuerySnapshot<Map<String, Object?>> snapshot) =>
      _custom = snapshot.docs.map(_fromDoc).toList()..sort(types.compareTypesByName);

  static EventType _fromDoc(DocumentSnapshot<Map<String, Object?>> doc) {
    final data = doc.data()!;
    return EventType(
      id: doc.id,
      name: data[EventTypeFields.name]! as String,
      builtIn: false,
      removed: data[EventTypeFields.removed]! as bool,
    );
  }
}
