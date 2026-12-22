import 'package:cloud_firestore/cloud_firestore.dart';

import '../local/local_settings.dart';
import '../repositories.dart';
import 'household_event_repository.dart';
import 'household_event_type_repository.dart';
import 'household_pet_repository.dart';

/// Opens the event log of the household [householdId] for its member [uid].
/// Reads only what the phone already has, so it doesn't wait for the
/// network; the rest arrives on the repositories' streams.
Future<LogRepositories> openHouseholdLog(
  FirebaseFirestore firestore,
  LocalSettings settings,
  Clock clock,
  IdGenerator ids, {
  required String householdId,
  required String uid,
}) async {
  final types = await HouseholdEventTypeRepository.open(
    firestore,
    householdId,
    source: Source.cache,
  );
  return LogRepositories(
    pets: HouseholdPetRepository(firestore, householdId, clock, ids),
    eventTypes: types,
    events: HouseholdEventRepository(firestore, householdId, types, settings, uid, clock, ids),
  );
}
