# Contract: Repositories

The data interfaces the screens use, added to `lib/data/repositories.dart` beside spec 001's (`specs/001-medical-event-log/contracts/repositories.md`). Each has a Firestore implementation in `lib/data/household/`, tested against `fake_cloud_firestore` (research §14).

## Spec 001's repositories, for a household

`HouseholdPetRepository`, `HouseholdEventTypeRepository` and `HouseholdEventRepository` implement spec 001's three interfaces on one household's subcollections, with the same behavior and errors. The differences:
- `EventRepository.log` sets `loggedBy` to the signed-in person. `update` sets `editedBy` and `editedAt` (FR-006).
- Custom types get household ids (research §5).
- `lastLoggedPetId()` reads the phone setting for that household (research §10).
- Streams emit other members' changes as they arrive (FR-007).
- Writes return once Firestore has queued them, without waiting for the server, so saving works offline. A write the rules refuse later is reported to the app's error handler as a failed save, without the record's text (research §11).

## `AccountRepository`

```dart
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
  /// 400 UTF-16 code units after trimming. Updates the name in every household the person is in (FR-012).
  Future<void> rename(String displayName);

  /// Throws [StillOwner] naming the households the person owns (FR-014).
  /// Asks them to sign in again first (research §13).
  Future<void> deleteAccount();
}
```

`SignedIn` says whether this was the person's first sign-in, that is, no `people/{uid}` existed, which `signIn` then creates named from the account (data-model.md; user's decision while building T015, 2026-12-14), so the app can create their household or let them join one (FR-002). `SignInMethod` is `google` or `apple`. Apple is offered only on iOS.

## `HouseholdRepository`

```dart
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
  /// Leaves the phone's records for [bringPhoneRecords]. Throws
  /// [AlreadyMoving], creating nothing, while they are moving into another.
  Future<Household> create();

  /// Moves the phone's records into an existing household, with each pet id
  /// in [samePets] matched to the household pet it names (Clarifications
  /// 2026-11-29). An unfinished move into that household carries on with the
  /// [samePets] it started with, and one still running is joined (research
  /// §4). [onProgress] runs each time the server has taken a batch of them.
  /// Throws [AlreadyMoving], moving nothing, while a move into another
  /// household or for someone else is running.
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
```

## `InviteRepository`

```dart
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
```

## Errors

In `lib/data/repository_errors.dart`, which `lib/data/repositories.dart` exports:

- `NotOnline`: signing in found no connection.
- `StillOwner(List<Household>)`: the caller owns these households, so must hand them over or delete them first.
- `InviteRefused(reason)`: `used`, `cancelled`, `expired` or `notAnInvite`.
- `AlreadyMoving(householdId, householdName, done, tryAgain)`: the phone's records are already moving into that household, or for someone else. `householdName` is null when the person can't read it, `done` ends as that move does, and `tryAgain` runs it again once it has failed, with the matched pets it started with (research §4).
- The household actions of `HouseholdRepository` and `InviteRepository` wait for the server, so writes the rules refuse surface as `FirebaseException` with code `permission-denied`. Screens show them as "You can't do that in this household" (FR-010, research §11). `join` is the exception: when the rules refuse it, it throws `InviteRefused`, with `used` or `cancelled` if the invite has changed meanwhile and `expired` if it is still pending.
