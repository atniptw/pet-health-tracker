import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../domain/household.dart';
import '../../domain/names.dart';
import '../../domain/pet.dart';
import '../local/local_settings.dart';
import '../local/phone_records.dart';
import '../repositories.dart';
import 'documents.dart';
import 'my_households.dart';
import 'paths.dart';
import 'record_move.dart';
import 'refused_reads.dart';

/// [HouseholdRepository] on Firestore, for the person signed in to Firebase
/// Auth. Its actions wait for the server (research §11).
class FirestoreHouseholdRepository implements HouseholdRepository {
  FirestoreHouseholdRepository(
    this._auth,
    this._firestore,
    this._phone,
    this._settings,
    this._ids,
  ) {
    _auth.authStateChanges().listen((user) {
      if (user == null) _forgetRunning();
    });
  }

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final PhoneRecords _phone;
  final LocalSettings _settings;
  final IdGenerator _ids;

  late RecordMove _move = RecordMove(_firestore, _phone, _settings);

  /// The household started since signing in, or being created. Kept once it
  /// is created, since the app offers to start one until it has opened it.
  Future<Household>? _started;

  /// Signing out clears Firestore's cache, which leaves writes on their way
  /// unanswered, so what waits for them must not be joined after signing in
  /// again.
  void _forgetRunning() {
    _move = RecordMove(_firestore, _phone, _settings);
    _started = null;
  }

  String get _uid => _auth.currentUser!.uid;

  @override
  Stream<List<Household>> watchMine() => watchMyHouseholds(
    _firestore.doc(personPath(_uid)).snapshots(includeMetadataChanges: true),
    watch,
  );

  /// Emits null once the household is deleted or the person is no longer a
  /// member, when the rules refuse reading it.
  @override
  Stream<Household?> watch(String householdId) => nullOnceRefused(
    _firestore
        .doc(householdPath(householdId))
        .snapshots()
        .map((doc) => doc.exists ? _fromDoc(doc) : null),
  );

  /// A member is listed once their name has arrived.
  @override
  Stream<List<Member>> watchMembers(String householdId) => Stream.multi((out) {
    List<Membership>? memberships;
    Map<String, String>? names;
    void emit() {
      if (memberships == null || names == null) return;
      out.add(_members(memberships!, names!));
    }

    final subscriptions = [
      _firestore.collection(membersPath(householdId)).snapshots().listen((snapshot) {
        memberships = snapshot.docs.map(_membershipFromDoc).toList();
        emit();
      }, onError: out.addError),
      watchNames(householdId).listen((latest) {
        names = latest;
        emit();
      }, onError: out.addError),
    ];
    out.onCancel = () => Future.wait([for (final each in subscriptions) each.cancel()]);
  });

  @override
  Stream<Map<String, String>> watchNames(String householdId) => _firestore
      .collection(namesPath(householdId))
      .snapshots()
      .map(
        (snapshot) => {
          for (final doc in snapshot.docs) doc.id: doc.data()[NameFields.displayName]! as String,
        },
      );

  @override
  Stream<Membership?> watchMyMembership(String householdId) => nullOnceRefused(
    _firestore
        .doc('${membersPath(householdId)}/$_uid')
        .snapshots()
        .map((doc) => doc.exists ? _membershipFromDoc(doc) : null),
  );

  @override
  Future<Household> create() {
    if (_started case final started?) return started;
    late final Future<Household> started;
    started = _create(_uid).onError((Object error, StackTrace stack) {
      if (_started == started) _started = null;
      Error.throwWithStackTrace(error, stack);
    });
    return _started = started;
  }

  Future<Household> _create(String uid) async {
    final person = _firestore.doc(personPath(uid));
    // Read from the server, so a phone that is offline fails here rather
    // than waiting on the batch.
    final data = (await person.get(const GetOptions(source: Source.server))).data()!;
    final displayName = data[PersonFields.displayName]! as String;
    final household = Household(id: _ids(), name: defaultHouseholdName(displayName), ownerId: uid);
    final batch = _firestore.batch()
      ..set(_firestore.doc(householdPath(household.id)), {
        HouseholdFields.name: household.name,
        HouseholdFields.ownerId: uid,
        HouseholdFields.createdAt: FieldValue.serverTimestamp(),
      })
      ..set(_firestore.doc('${membersPath(household.id)}/$uid'), {
        MemberFields.role: Role.owner.name,
        MemberFields.joinedAt: FieldValue.serverTimestamp(),
      })
      ..set(_firestore.doc('${namesPath(household.id)}/$uid'), {
        NameFields.displayName: displayName,
      })
      ..update(person, {
        PersonFields.households: FieldValue.arrayUnion([household.id]),
      });
    await batch.commit();
    return household;
  }

  @override
  Future<void> bringPhoneRecords(
    String householdId, {
    Map<String, String> samePets = const {},
    void Function()? onProgress,
  }) => _move.into(householdId, uid: _uid, samePets: samePets, onProgress: onProgress);

  /// Asks about every pair whose names match trimmed and ignoring case,
  /// archived pets included, by the phone pet's name. An unfinished move into
  /// the household keeps to the answers it started with.
  @override
  Future<List<SamePetQuestion>> samePets(String householdId) async {
    if (await _settings.movingToHousehold() == householdId) return const [];
    final phonePets = (await _phone.read()).pets..sort(comparePetsByName);
    final snapshot = await _firestore
        .collection(petsPath(householdId))
        .get(const GetOptions(source: Source.server));
    final householdPets = snapshot.docs.map(petFromDoc).toList()..sort(comparePetsByName);
    return [
      for (final phonePet in phonePets)
        for (final householdPet in householdPets)
          if (_nameKey(phonePet.name) == _nameKey(householdPet.name))
            SamePetQuestion(
              phonePetId: phonePet.id,
              phonePetName: phonePet.name,
              householdPetId: householdPet.id,
              householdPetName: householdPet.name,
            ),
    ];
  }

  @override
  Future<void> rename(String householdId, String name) async => _firestore
      .doc(householdPath(householdId))
      .update({HouseholdFields.name: validHouseholdName(name)});

  @override
  Future<void> setRole(String householdId, String uid, Role role) => throw UnimplementedError();

  @override
  Future<void> handOver(String householdId, String uid) => throw UnimplementedError();

  @override
  Future<void> remove(String householdId, String uid) => throw UnimplementedError();

  @override
  Future<void> leave(String householdId) => throw UnimplementedError();

  @override
  Future<void> delete(String householdId) => throw UnimplementedError();

  static String _nameKey(String name) => name.trim().toLowerCase();

  /// The [memberships] whose names are in [names], in [Role] order, then by
  /// name.
  static List<Member> _members(List<Membership> memberships, Map<String, String> names) {
    final byDisplayName = byName<Member>(
      name: (member) => member.displayName,
      id: (member) => member.uid,
    );
    return [
      for (final Membership(:uid, :role) in memberships)
        if (names[uid] case final displayName?)
          Member(uid: uid, displayName: displayName, role: role),
    ]..sort((a, b) {
      final byRole = a.role.index.compareTo(b.role.index);
      return byRole != 0 ? byRole : byDisplayName(a, b);
    });
  }

  static Household _fromDoc(DocumentSnapshot<Map<String, Object?>> doc) {
    final data = doc.data()!;
    return Household(
      id: doc.id,
      name: data[HouseholdFields.name]! as String,
      ownerId: data[HouseholdFields.ownerId]! as String,
    );
  }

  static Membership _membershipFromDoc(DocumentSnapshot<Map<String, Object?>> doc) =>
      Membership(uid: doc.id, role: Role.values.byName(doc.data()![MemberFields.role]! as String));
}
