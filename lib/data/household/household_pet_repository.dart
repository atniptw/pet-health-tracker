import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/names.dart';
import '../../domain/pet.dart';
import '../repositories.dart';
import 'paths.dart';
import 'queued_write.dart';

/// [PetRepository] on one household's `pets` in Firestore. Writes return
/// once queued (research §11), and other members' changes arrive on the
/// streams.
class HouseholdPetRepository implements PetRepository {
  HouseholdPetRepository(FirebaseFirestore firestore, String householdId, this._clock, this._ids)
    : _pets = firestore.collection(petsPath(householdId));

  final CollectionReference<Map<String, Object?>> _pets;
  final Clock _clock;
  final IdGenerator _ids;

  @override
  Stream<List<Pet>> watchActive() => _byName(archived: false);

  @override
  Stream<List<Pet>> watchArchived() => _byName(archived: true);

  @override
  Stream<Pet?> watch(String id) =>
      _pets.doc(id).snapshots().map((doc) => doc.exists ? _fromDoc(doc) : null);

  @override
  Future<Pet> add({required String name, required Species species}) async {
    final pet = Pet(
      id: _ids(),
      name: validPetName(name),
      species: species,
      createdAt: _clock().toUtc(),
    );
    queueWrite(
      'Adding a pet',
      () => _pets.doc(pet.id).set({
        PetFields.name: pet.name,
        PetFields.species: pet.species.id,
        PetFields.archived: false,
        PetFields.createdAt: Timestamp.fromDate(pet.createdAt),
      }),
    );
    return pet;
  }

  @override
  Future<void> update(String id, {required String name, required Species species}) async {
    final values = {PetFields.name: validPetName(name), PetFields.species: species.id};
    queueWrite('Changing a pet', () => _pets.doc(id).update(values));
  }

  @override
  Future<void> setArchived(String id, bool archived) async {
    queueWrite('Archiving a pet', () => _pets.doc(id).update({PetFields.archived: archived}));
  }

  /// Pets with the given [archived] flag, by name ignoring case, then by id
  /// so pets with the same name keep their places.
  Stream<List<Pet>> _byName({required bool archived}) => _pets
      .where(PetFields.archived, isEqualTo: archived)
      .snapshots()
      .map((snapshot) => snapshot.docs.map(_fromDoc).toList()..sort(_compareByName));

  static final _compareByName = byName<Pet>(name: (pet) => pet.name, id: (pet) => pet.id);

  static Pet _fromDoc(DocumentSnapshot<Map<String, Object?>> doc) {
    final data = doc.data()!;
    return Pet(
      id: doc.id,
      name: data[PetFields.name]! as String,
      species: Species.fromId(data[PetFields.species]! as String),
      archived: data[PetFields.archived]! as bool,
      createdAt: (data[PetFields.createdAt]! as Timestamp).toDate().toUtc(),
    );
  }
}
