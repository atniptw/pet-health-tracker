import 'package:cloud_firestore/cloud_firestore.dart';

import '../local/local_settings.dart';
import '../local/phone_records.dart';
import '../repository_errors.dart';
import 'documents.dart';
import 'household_event_type_repository.dart';
import 'my_households.dart';
import 'paths.dart';

/// The most writes Firestore takes in one batch.
const _batchLimit = 500;

/// Moves the phone's records into a household, leaving them on the phone
/// until the server has every one (research §4).
class RecordMove {
  RecordMove(this._firestore, this._phone, this._settings);

  final FirebaseFirestore _firestore;
  final PhoneRecords _phone;
  final LocalSettings _settings;

  ({
    String householdId,
    String uid,
    Future<void> done,
    Future<void> Function(void Function() onProgress) tryAgain,
  })?
  _running;

  /// Runs each time the server has taken a batch of the move running.
  void Function()? _onProgress;

  /// Moves everything on the phone into [householdId], logged by [uid], with
  /// the events of each pet in [samePets] going to the household pet it
  /// names. Carries on an unfinished move into [householdId] with the
  /// [samePets] it started with, and joins one that is still running.
  ///
  /// Throws [AlreadyMoving] while a move into another household or for
  /// someone else is running, since both would send the same records.
  ///
  /// Runs [onProgress] each time the server has taken a batch, in place of
  /// that of the call it joined.
  Future<void> into(
    String householdId, {
    required String uid,
    required Map<String, String> samePets,
    void Function()? onProgress,
  }) {
    final running = _running;
    if (running != null && (running.householdId != householdId || running.uid != uid)) {
      return throwIfRunning();
    }
    _onProgress = onProgress;
    if (running != null) return running.done;
    final done = _start(householdId, uid, samePets).whenComplete(() => _running = null);
    _running = (
      householdId: householdId,
      uid: uid,
      done: done,
      tryAgain: (onProgress) =>
          into(householdId, uid: uid, samePets: samePets, onProgress: onProgress),
    );
    return done;
  }

  /// Throws [AlreadyMoving] while a move is running.
  Future<void> throwIfRunning() async {
    if (_running case final running?) {
      final household = await watchHousehold(_firestore, running.householdId).first;
      throw AlreadyMoving(
        running.householdId,
        householdName: household?.name,
        done: running.done,
        tryAgain: running.tryAgain,
      );
    }
  }

  Future<void> _start(String householdId, String uid, Map<String, String> samePets) async {
    // Read from the server, so a phone that is offline fails here rather
    // than waiting on the first batch.
    final types = await HouseholdEventTypeRepository.open(
      _firestore,
      householdId,
      source: Source.server,
    );
    final resuming = await _settings.movingToHousehold() == householdId;
    if (!resuming) await _settings.setMovingToHousehold(householdId, samePets: samePets);
    final matched = await _settings.movingSamePets();
    final arrived = resuming ? await _arrived(householdId) : const <String>{};
    final records = await _phone.read();
    final missing = (
      pets: [
        for (final pet in records.pets)
          if (!matched.containsKey(pet.id) && !arrived.contains(pet.id)) pet,
      ],
      types: records.types,
      events: [
        for (final event in records.events)
          if (!arrived.contains(event.id)) event,
      ],
    );
    await _send(missing, householdId, uid, matched, types);
    await _phone.delete(records);
    await _settings.clearMovingToHousehold();
  }

  /// Writes [records], types and pets before the events that name them.
  Future<void> _send(
    RecordSet records,
    String householdId,
    String uid,
    Map<String, String> matched,
    HouseholdEventTypeRepository types,
  ) async {
    final writes = _BatchedWrites(_firestore, () => _onProgress?.call());
    final typeIds = <String, String>{};
    for (final type in records.types) {
      await writes.add((batch) => typeIds[type.id] = types.resolveMoved(batch, type));
    }
    for (final pet in records.pets) {
      final doc = _firestore.doc('${petsPath(householdId)}/${pet.id}');
      await writes.add((batch) => batch.set(doc, petToDoc(pet)));
    }
    for (final event in records.events) {
      final doc = _firestore.doc('${eventsPath(householdId)}/${event.id}');
      final data = {
        ...eventToDoc(event),
        EventFields.petId: matched[event.petId] ?? event.petId,
        EventFields.typeId: typeIds[event.typeId] ?? event.typeId,
        EventFields.loggedBy: uid,
      };
      await writes.add((batch) => batch.set(doc, data));
    }
    await writes.commit();
  }

  /// The ids of the pets and events that the server has in [householdId],
  /// whoever moved them: someone else may have been signed in when the move
  /// started. Moving them again would undo members' changes to them, or be
  /// refused.
  Future<Set<String>> _arrived(String householdId) async {
    const fromServer = GetOptions(source: Source.server);
    final pets = await _firestore.collection(petsPath(householdId)).get(fromServer);
    final events = await _firestore.collection(eventsPath(householdId)).get(fromServer);
    return {
      for (final doc in [...pets.docs, ...events.docs])
        if (!doc.metadata.hasPendingWrites) doc.id,
    };
  }
}

/// Writes gathered into batches of up to [_batchLimit], each committed by
/// the server before the next starts.
class _BatchedWrites {
  _BatchedWrites(this._firestore, this._onCommitted) : _batch = _firestore.batch();

  final FirebaseFirestore _firestore;
  final void Function() _onCommitted;
  WriteBatch _batch;
  int _count = 0;

  /// Adds [write], which makes at most one write.
  Future<void> add(void Function(WriteBatch batch) write) async {
    write(_batch);
    if (++_count == _batchLimit) await commit();
  }

  Future<void> commit() async {
    if (_count == 0) return;
    await _batch.commit();
    _onCommitted();
    _batch = _firestore.batch();
    _count = 0;
  }
}
