import '../domain/event_type.dart';
import '../domain/household.dart';
import '../domain/invite.dart';
import '../domain/medical_event.dart';
import '../domain/person.dart';
import '../domain/pet.dart';

/// Reads and changes the caregiver's pets.
abstract interface class PetRepository {
  /// Pets not archived, by name.
  Stream<List<Pet>> watchActive();

  /// Archived pets, by name.
  Stream<List<Pet>> watchArchived();

  /// The pet with [id], or null if there is none.
  Stream<Pet?> watch(String id);

  /// Throws [ArgumentError] for a name that is empty after trimming or over
  /// 40 characters.
  Future<Pet> add({required String name, required Species species});

  /// Throws [ArgumentError] for a name that is empty after trimming or over
  /// 40 characters.
  Future<void> update(String id, {required String name, required Species species});

  Future<void> setArchived(String id, bool archived);
}

/// Reads and removes event types; new custom types are created by
/// [EventRepository.log] and [EventRepository.update].
abstract interface class EventTypeRepository {
  /// Built-in types in their order, then custom types not removed, by name.
  Stream<List<EventType>> watchOffered();

  /// Custom types not removed, by name.
  Stream<List<EventType>> watchCustom();

  /// Any type, including removed custom ones.
  Future<EventType> byId(String id);

  /// The type whose name matches [typed] by [matchKey], among the last loaded
  /// types; null if the name is new.
  EventType? match(String typed);

  /// Removes a custom type from the list; past events keep it.
  Future<void> remove(String customId);
}

/// The event type the caregiver picked.
sealed class TypeChoice {}

/// A type that already exists.
final class ExistingType extends TypeChoice {
  ExistingType(this.typeId);

  final String typeId;

  @override
  bool operator ==(Object other) => other is ExistingType && other.typeId == typeId;

  @override
  int get hashCode => typeId.hashCode;
}

/// A name the caregiver typed, saved as a new custom type unless it matches
/// an existing one.
final class NewTypeName extends TypeChoice {
  NewTypeName(this.name);

  final String name;

  @override
  bool operator ==(Object other) => other is NewTypeName && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

/// Reads and changes medical events.
abstract interface class EventRepository {
  /// The pet's events, newest first.
  Stream<List<MedicalEvent>> watchForPet(String petId);

  /// The event with [id], or null if there is none.
  Stream<MedicalEvent?> watch(String id);

  /// Writes the event, any new or un-removed custom type and the last logged
  /// pet in one transaction.
  ///
  /// Throws [ArgumentError] when [occurredAt] is after now, the pet is
  /// archived, a detail key isn't one of the type's questions, or a value
  /// doesn't fit its question.
  Future<MedicalEvent> log({
    required String petId,
    required TypeChoice type,
    required DateTime occurredAt,
    Map<String, Object> details = const {},
    String? note,
  });

  /// Throws [ArgumentError] as [log] does, except that an archived pet is
  /// allowed when it is the event's current pet.
  Future<void> update(
    String id, {
    required String petId,
    required TypeChoice type,
    required DateTime occurredAt,
    required Map<String, Object> details,
    String? note,
  });

  Future<void> delete(String id);

  /// The pet most recently logged for, or null if none has been.
  Future<String?> lastLoggedPetId();
}

/// The repositories of one event log: the phone's own, or a household's.
class LogRepositories {
  const LogRepositories({required this.pets, required this.eventTypes, required this.events});

  final PetRepository pets;
  final EventTypeRepository eventTypes;
  final EventRepository events;
}

/// The current time: `DateTime.now` in the app, fixed in tests.
typedef Clock = DateTime Function();

/// A new unique id: a random UUID in the app, sequential in tests.
typedef IdGenerator = String Function();

/// Who is signed in, and signing in and out.
abstract interface class AccountRepository {
  /// The signed-in person, or null while signed out.
  Stream<Person?> watchPerson();

  /// Signs in with Google, or with Apple on iOS (FR-001). Returns null if
  /// the person closed the sign-in sheet. Throws [NotOnline] when there is
  /// no connection. Leaves them signed out if it throws.
  Future<SignedIn?> signIn(SignInMethod method);

  /// Events this person logged or changed that haven't reached the household
  /// yet (research §12).
  Future<int> unsentChanges();

  /// Signs out and clears the household records from the phone.
  Future<void> signOut();

  /// Throws [ArgumentError] for a name that isn't 1–40 characters and at most
  /// 400 UTF-16 code units after trimming. Updates the name in every
  /// household the person is in (FR-012).
  Future<void> rename(String displayName);

  /// Throws [StillOwner] naming the households the person owns (FR-014).
  /// Asks them to sign in again first (research §13).
  Future<void> deleteAccount();
}

/// A completed sign-in: whether it was the person's first, so the app can
/// create their household or let them join one (FR-002).
class SignedIn {
  const SignedIn({required this.firstTime});

  final bool firstTime;

  @override
  bool operator ==(Object other) => other is SignedIn && other.firstTime == firstTime;

  @override
  int get hashCode => firstTime.hashCode;
}

/// Apple is offered only on iOS.
enum SignInMethod { google, apple }

/// The households a person belongs to, and what members do with them.
abstract interface class HouseholdRepository {
  /// The households the signed-in person belongs to, by name.
  Stream<List<Household>> watchMine();

  Stream<Household?> watch(String householdId);

  /// Members with their names and levels, owner first, then admins, then
  /// members, each by name (FR-011).
  Stream<List<Member>> watchMembers(String householdId);

  /// Names of everyone who has logged or edited an event in the household,
  /// including former members; a uid missing here is shown as
  /// "Former member" (FR-016).
  Stream<Map<String, String>> watchNames(String householdId);

  /// The signed-in person's own membership; emits null once they are no
  /// longer a member (research §11).
  Stream<Membership?> watchMyMembership(String householdId);

  /// Creates a household owned by the signed-in person (FR-002), or returns
  /// the one started since they signed in, so that starting twice makes one.
  /// Leaves the phone's records for [bringPhoneRecords].
  Future<Household> create();

  /// Moves the phone's records into an existing household, with each pet id
  /// in [samePets] matched to the household pet it names (Clarifications
  /// 2026-11-29). An unfinished move into that household carries on with the
  /// [samePets] it started with, and one still running is joined (research
  /// §4). [onProgress] runs each time the server has taken a batch of them.
  Future<void> bringPhoneRecords(
    String householdId, {
    Map<String, String> samePets = const {},
    void Function()? onProgress,
  });

  /// The phone's pets with the same name as a pet in the household; none
  /// while a move into it is unfinished, since it has its answers.
  Future<List<SamePetQuestion>> samePets(String householdId);

  /// Throws [ArgumentError] for an invalid name (FR-003).
  Future<void> rename(String householdId, String name);

  Future<void> setRole(String householdId, String uid, Role role);

  /// Makes [uid] the owner and the caller an admin (FR-014).
  Future<void> handOver(String householdId, String uid);

  /// Removes another member (FR-013).
  Future<void> remove(String householdId, String uid);

  /// The caller leaves; throws [StillOwner] for the owner (FR-014).
  Future<void> leave(String householdId);

  /// Deletes the household and everything in it (FR-015).
  Future<void> delete(String householdId);
}

/// One of the phone's pets with the same name as a household pet, asked
/// about when bringing records (Clarifications 2026-11-29).
class SamePetQuestion {
  const SamePetQuestion({
    required this.phonePetId,
    required this.phonePetName,
    required this.householdPetId,
    required this.householdPetName,
  });

  final String phonePetId;
  final String phonePetName;
  final String householdPetId;
  final String householdPetName;

  @override
  bool operator ==(Object other) =>
      other is SamePetQuestion &&
      other.phonePetId == phonePetId &&
      other.phonePetName == phonePetName &&
      other.householdPetId == householdPetId &&
      other.householdPetName == householdPetName;

  @override
  int get hashCode => Object.hash(phonePetId, phonePetName, householdPetId, householdPetName);
}

/// Invites to a household, made and used in person (FR-004).
abstract interface class InviteRepository {
  /// A new pending invite, valid for 15 minutes.
  Future<Invite> create(String householdId);

  /// The invite as it changes: used, cancelled or expired.
  Stream<Invite> watch(Invite invite);

  Future<void> cancel(Invite invite);

  /// Joins as a Member straight away, unless already in the household, and
  /// returns the household. Throws [InviteRefused] saying why for a used,
  /// cancelled, expired or unreadable code (story 2 scenarios 1 and 3). The
  /// phone's records stay on it: the app then asks where they go and moves
  /// them with [HouseholdRepository.bringPhoneRecords], into this household or
  /// a new one from [HouseholdRepository.create] (FR-002, research §6).
  Future<Household> join(InviteCode code);
}

/// Signing in needs a connection, and there is none.
class NotOnline implements Exception {}

/// The caller owns [households], so must hand them over or delete them
/// first (FR-014).
class StillOwner implements Exception {
  const StillOwner(this.households);

  final List<Household> households;
}

/// Why [InviteRepository.join] refused a code.
enum InviteRefusal { used, cancelled, expired, notAnInvite }

class InviteRefused implements Exception {
  const InviteRefused(this.reason);

  final InviteRefusal reason;
}
