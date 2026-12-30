---

description: "Tasks for shared households"
---

# Tasks: Shared Households

**Input**: Design documents from `specs/002-shared-households/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/firestore.md, contracts/repositories.md, contracts/screens.md, quickstart.md

**Tests**: The constitution (principle IV) requires tests with every behavior change, allow and deny tests for every rules path, and coverage at 100%. Each task is one commit that includes its own tests, written first.

## How to do a task

Follow *Implementing a task* in `CLAUDE.md`: read the task and the spec sentences behind its **Covers** ids, write the failing tests first (`./scripts/fails-without-fix.sh <test files>` shows them failing against `HEAD` once the code is written), build until `./scripts/test.sh <test files>` and `./scripts/check.sh` pass, check `./scripts/spec-coverage.sh specs/002-shared-households`, tick the task and add its row to `build-log.md`, review with `targeted-review`, then commit. Merge after the last task of each phase, and start each phase in a fresh session. Rules tests run with `npm --prefix firestore-tests test`, and `check.sh` runs them too. Rules test names carry their ids like Dart test names, for example ``test(`002-SC-003: a non-member can't read a household`, …)``, which `spec-coverage.sh` reads as it does Dart test names.

Nothing a tester can reach changes until T020, which adds "Share with others" together with the whole flow behind it (constitution III). Screens built before then are tested but not reachable. During the rebuild period, don't read the `pre-rebuild` tag, earlier history or the parked branches from before the rebuild for how to build anything (constitution III).

**Covers ids**: `002-US<story>-S<scenario>` for the spec's acceptance scenarios (numbered in order under each story), and `002-FR-NNN`, `002-EC-NN` (edge cases, numbered in order) and `002-SC-NNN` for its requirements, edge cases and success criteria.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies on incomplete tasks)
- **[Story]**: Which user story this task belongs to (US1–US6)

## Path Conventions

One Flutter package, as in spec 001: `lib/domain/`, `lib/data/` (with the Firestore code in `lib/data/household/`), `lib/ui/`, with tests mirroring them in `test/`, journey tests in `test/journeys/` and shared helpers in `test/support/`. Rules in `firestore.rules`, their tests in `firestore-tests/rules.test.js` (plan.md, Project Structure).

---

## Phase 1: Setup

**Purpose**: The dependencies and the test doubles every later task uses

- [x] T001 Add `firebase_auth: ^7.1.0`, `cloud_firestore: ^7.2.0`, `google_sign_in: ^7.2.0`, `qr_flutter: ^4.1.0` and `mobile_scanner: ^7.5.0` to `dependencies`, and `fake_cloud_firestore: ^4.5.0` and `firebase_auth_mocks: ^0.16.0` to `dev_dependencies` in `pubspec.yaml`, raising `firebase_core` to `^5.2.0` and `firebase_crashlytics` to `^6.1.0`, which they need (research §3, §6, §14; user's decision while building T001, 2026-11-29). Run `flutter pub get` and commit `pubspec.lock`. Add `test/support/fake_household_test.dart` checking that a `FakeFirebaseFirestore` write is seen by a snapshot listener, and that a `MockFirebaseAuth` signed in as a given uid reports it. Check that `flutter build apk --debug` and `flutter build ios --debug --no-codesign` still succeed with the new plugins, raising Android's `minSdk` in `android/app/build.gradle.kts` only if a plugin requires it. Create `specs/002-shared-households/build-log.md` with the same header and columns as spec 001's, and its first row. Merge this task's PR before starting the rest, so CI confirms the build and the Android smoke test with the new plugins. Commit type `build:`.

---

## Phase 2: Foundational

**Purpose**: Domain types, the rules, the repository interfaces and their Firestore implementations. Nothing here is visible in the app.

**⚠️ CRITICAL**: No screen work can begin until this phase is complete

- [x] T002 [P] Create `Person` (`uid`, `displayName`) in `lib/domain/person.dart`, and `Household` (`id`, `name`, `ownerId`), `Role` (`owner`, `admin`, `member`), `Membership` (`uid`, `role`) and `Member` (`uid`, `displayName`, `role`) in `lib/domain/household.dart`, with value equality, tests in `test/domain/person_test.dart` and `test/domain/household_test.dart`. `Role` answers what each level may do, exactly as FR-009's list: `canInvite`, `canCancelInvites`, `canRename`, `canRemove(Role target)` (admin: only `member`; owner: anyone but themself), `canChangeLevels`, `canHandOver`, `canDeleteHousehold`, `canLeave` (all but the owner). `String defaultHouseholdName(String displayName)` is "{displayName}'s household", cut to 40 characters. Display names use 001's name check, `checkedNameLength` in `lib/domain/names.dart` ("Required; trimmed; 1–40 characters"). **Covers**: 002-FR-009, 002-FR-012, 002-FR-014.
- [x] T003 [P] Create `Invite` (`token`, `householdId`, `expiresAt`, `status`: `pending`, `used`, `cancelled`, plus `isExpired(DateTime now)`) and `InviteCode` in `lib/domain/invite.dart`, with tests in `test/domain/invite_test.dart`. `InviteCode.parse(String)` reads `pht-join:{householdId}:{token}` and returns null for anything else; `toString()` writes it. `String newInviteToken(Random random)` is 128 random bits, base64url without padding (research §6). **Covers**: 002-FR-004.
- [x] T004 [P] Create `String customTypeId(String matchKey)` in `lib/domain/custom_type_id.dart`: `c_` followed by the base64url encoding, without padding, of the SHA-256 of the match key's UTF-8 bytes (research §5; user's decision while building T004, 2026-11-30), adding `crypto` to `dependencies`, with tests in `test/domain/custom_type_id_test.dart` (same key, same id; different keys, different ids; no `/` in any id; a 1-character name with many accent marks stays under 1,500 bytes).
- [x] T005 Add `loggedBy`, `editedBy` and `editedAt` (all nullable, null for events stored on the phone) to `MedicalEvent` in `lib/domain/medical_event.dart`, included in value equality, with tests in `test/domain/medical_event_test.dart`. Phone events keep working unchanged.
- [x] T039 The app's name check, `checkedNameLength` in `lib/domain/names.dart`, also refuses a name over 400 UTF-16 code units, and its note check, in `lib/domain/medical_event.dart`, a note over 10,000, what the rules' `string.size()` counts, each with 001's length error, so the app never saves a name or note the rules refuse (a 40-character name can be longer: 40 family emoji are 440 units). The pet name, "What happened?" and note fields stop typing at the same caps, through a `CodeUnitLimit` formatter in `lib/ui/common/code_unit_limit.dart` (user's decision while building T039, 2026-12-01). Tests in `test/domain/names_test.dart`, `test/domain/medical_event_test.dart`, `test/ui/common/code_unit_limit_test.dart` and the three fields' screen tests; 001's `contracts/screens.md` field lines updated. Update research §7, which says the rules' bounds accept every name and note the app saves, spec 001's `data-model.md` name and note rows, and the Changed and To undo lines of 001's `decisions.md` D-001 (user's decisions while building T004, 2026-11-30).
- [x] T006 Replace the deny-all `firestore.rules` with the rules for `people/{uid}`, `households/{h}`, `households/{h}/members/{uid}` (creator only) and `households/{h}/names/{uid}`, exactly as in `contracts/firestore.md` ("valid name: a string of 1–400 by `string.size()`", research §7), and deny everything else (depends on dev-workflow T018 in `docs/dev-workflow/tasks.md`, so the ids in these tests' names count). In `firestore-tests/rules.test.js`, an allow and a deny test for each of their table lines, including: creating a household needs its owner membership in the same batch; a non-member can't read a household; a `people` document's `households` can't lose an entry. Update `CLAUDE.md` *Project state*, which says the rules deny every read and write. Deploys stay off, so nothing is deployed. **Covers**: 002-FR-017, 002-SC-003.
- [x] T007 Add the rules for `households/{h}/pets`, `eventTypes` and `events` from `contracts/firestore.md`, with an allow and a deny test per table line in `firestore-tests/rules.test.js` (depends on T006): a member creates, updates and deletes; a non-member can't read or write; an event's `loggedBy` must be the caller and can't change; an update must set `editedBy` to the caller and `editedAt` no later than `request.time`; `note` "up to 10,000 by `string.size()`"; an unchanged rewrite is allowed (research §4); only the owner deletes pets and types. **Covers**: 002-FR-006, 002-FR-019.
- [x] T008 Add the rules for `households/{h}/invites` and joining from `contracts/firestore.md`, with an allow and a deny test per table line (depends on T006): an admin creates an invite with `createdAt` exactly `request.time` (user's decision while building T008, 2026-12-09); a Member can't; anyone signed in can get; only an admin or the owner can list; an admin cancels a pending invite; a joiner's batch (invite `used` by them, their membership as `member` with `inviteId`, their name, their `people` entry) is allowed while the invite is pending and unexpired, and refused when it is used, cancelled, expired, for another role, or without the invite change; a former member rejoining may rewrite their name document; a membership, the creator's or a joiner's, has only `role`, `joinedAt` and the joiner's `inviteId`, with `joinedAt` the server's time (user's decision while building T008, 2026-12-09). **Covers**: 002-FR-004.
- [x] T009 Add the rules for changing levels, handing over, removing, leaving and deleting from `contracts/firestore.md`, with an allow and a deny test per table line (depends on T006): the owner makes a member an admin and back; an admin can't change levels; a handover changes `ownerId` and both roles in one batch, and is refused with any part missing; an admin removes a `member` but not an admin or the owner; the owner removes anyone but themself; anyone but the owner leaves; the owner deletes the household's documents, then the household, then their own membership; a person deletes their own name document in a household they have left. **Covers**: 002-FR-010, 002-FR-013, 002-FR-014, 002-FR-015.
- [x] T010 Add the phone settings from `data-model.md`, *On the phone*, to the local store: `current_household_id`, `last_logged_pet_id:{householdId}` and `moving_to_household`, read and written through a `LocalSettings` class in `lib/data/local/local_settings.dart`, with tests in `test/data/local/local_settings_test.dart`. 001's `last_logged_pet_id` key is unchanged.
- [x] T011 Add `AccountRepository`, `HouseholdRepository`, `InviteRepository` (whose `join(code)` returns the `Household`), `SignedIn`, `SignInMethod`, `SamePetQuestion` (`phonePetId`, `phonePetName`, `householdPetId`, `householdPetName`, data-model.md *Dart types*), and the errors `StillOwner(List<Household>)` and `InviteRefused(reason)` (`used`, `cancelled`, `expired`, `notAnInvite`) to `lib/data/repositories.dart`, exactly as in `contracts/repositories.md`, with tests in `test/data/repositories_test.dart` for the errors' values (depends on T002, T003).
- [x] T012 Create `lib/data/household/paths.dart` (document paths and field names from `data-model.md`) and `HouseholdPetRepository` in `lib/data/household/household_pet_repository.dart`, implementing spec 001's `PetRepository` on `households/{h}/pets` with the same behavior and errors as `LocalPetRepository` (by name ignoring case, then id; `ArgumentError` for an invalid name), with tests in `test/data/household/household_pet_repository_test.dart` on `FakeFirebaseFirestore`, including a change written by another client arriving on `watchActive`. Writes return once queued, without waiting for the server, and a write refused later is reported without the pet's name (research §11; user's decision while building T012, 2026-12-11) (depends on T010, T039). **Covers**: 002-EC-03.
- [x] T013 Create `HouseholdEventTypeRepository` in `lib/data/household/household_event_type_repository.dart`, implementing `EventTypeRepository` on `households/{h}/eventTypes` with custom type ids from `customTypeId` (research §5) and 001's matching and removal behavior, with tests in `test/data/household/household_event_type_repository_test.dart`: two clients typing the same new name write one type; a type removed by one client is removed for the other, and its past events keep it. Writes return once queued, as in T012 (depends on T004, T012). **Covers**: 002-EC-04.
- [x] T014 Create `HouseholdEventRepository` in `lib/data/household/household_event_repository.dart`, implementing `EventRepository` on `households/{h}/events` (depends on T005, T013): `log` sets `loggedBy` to the signed-in uid, `update` sets `editedBy` and `editedAt` as the server's time (user's decision while building T014, 2026-12-11), `lastLoggedPetId()` reads `last_logged_pet_id:{householdId}` from `LocalSettings`, writes return once queued, as in T012, and the ordering and errors are 001's. Tests in `test/data/household/household_event_repository_test.dart`: another client's event arrives on `watchForPet`; the last of two edits wins on both clients. **Covers**: 002-FR-007, 002-EC-01.
- [x] T015 Create the Firestore `AccountRepository` in `lib/data/household/account_repository.dart`, with tests in `test/data/household/account_repository_test.dart` on `MockFirebaseAuth` and `FakeFirebaseFirestore` (depends on T011): the Google and Apple sign-in sheets are passed in as functions (research §14), `signIn` returns null when the sheet is closed and `SignedIn.firstTime` when no `people/{uid}` exists, creating it named from the account (user's decision while building T015, 2026-12-14), `watchPerson` follows `people/{uid}`, `rename` checks the name and updates `people/{uid}` and the name document in every household the person is in, `unsentChanges` counts the person's events with pending writes, and `signOut` signs out and clears Firestore's cache through a passed-in function (research §12). `deleteAccount` is left to T037. **Covers**: 002-FR-001, 002-FR-012.
- [x] T040 `defaultHouseholdName` in `lib/domain/household.dart` also keeps the name within 400 UTF-16 code units, cutting at a whole character, so the rules accept the household T016 creates (a 400-unit display name plus "'s" is 402), with tests in `test/domain/household_test.dart` and `data-model.md`'s household `name` row updated (user's decision while building T039, 2026-12-01).
- [x] T016 Create `record_move.dart` in `lib/data/household/` and `HouseholdRepository.create`, `bringPhoneRecords`, `samePets` and `watchMine`, `watch`, `watchMembers`, `watchNames`, `watchMyMembership` in `lib/data/household/household_repository.dart`, with tests in `test/data/household/` (depends on T010, T012–T015, T040). `create` writes the household named `defaultHouseholdName`, the owner's membership, name and `people` entry in one batch. Moving the phone's records (research §4): pets and events keep their ids, custom types get household ids and their events follow, same-named pets in `samePets` take the household pet's id, `set` in batches of up to 500 each awaited, `moving_to_household` set from the first batch, and the SQLite rows deleted only after the last. The matched pets are saved as `moving_same_pets`, and a move run again uses them and skips the pets and events that have arrived (user's decisions while building T016, 2026-12-22). Tests: a move interrupted after its first batch and run again leaves every record exactly once (SC-004); a phone type matching a household type becomes it; `samePets` finds pets with the same trimmed, case-insensitive name. **Covers**: 002-US1-S1, 002-US1-S2, 002-FR-002, 002-SC-004.

**Checkpoint**: The rules and the household store are in place and tested; the app is unchanged.

---

## Phase 3: User Story 1 - Start sharing my pets (Priority: P1) 🎯 MVP

**Goal**: A caregiver signs in, a household is created holding everything they logged, and they keep logging in it.

**Independent Test**: Log events without signing in, sign in, then confirm every pet and event is in the new household, with nothing lost or duplicated (spec, story 1).

Every screen task calls `expectAccessible` in its screen's tests, and adds its steps to `test/support/robot.dart` (`signIn`, `startHousehold`, `invite`, `join`, …) for the journey tests. `test/support/` gains a test app that runs signed in, on `FakeFirebaseFirestore` and `MockFirebaseAuth`, with a second member's client for live updates.

- [x] T017 [US1] Create the session in `lib/ui/session/`: signed out, `AppScope` holds the SQLite repositories; signed in, the current household's Firestore ones (`current_household_id`, or the first of `watchMine` by name), and `AppScope` also holds the account and household repositories (`lib/ui/app_scope.dart`); T022 adds the invite repository, which it builds. Tests in `test/ui/session/`: signing in swaps the repositories under an open Log screen, which shows the household's pets (001's T036 and T041 handle the swap) (depends on T016). **Covers**: 002-FR-018.
- [x] T018 [US1] Create Sign in and Your name in `lib/ui/account/sign_in_screen.dart` and `lib/ui/account/your_name_screen.dart`, as in `contracts/screens.md`: "Continue with Google", "Continue with Apple" on iOS only, closing the sheet stays put, "You need to be online to sign in"; then "Your name, as the others in your household see it", filled in from the account, "Continue" for 1–40 characters, the field stopping at 40 characters and, through `CodeUnitLimit`, 400 UTF-16 code units (user's decision while building T039, 2026-12-01) (depends on T015). After a first sign-in, "Start a household" and "Join a household"; "Join a household" is added in T027. Tests in `test/ui/account/`. **Covers**: 002-FR-001, 002-FR-012.
- [x] T019 [US1] Create Start a household in `lib/ui/household/start_household_screen.dart`, with tests in `test/ui/household/start_household_screen_test.dart` (depends on T016, T018): it creates the household and moves the phone's records, showing "Moving your pets and events…", then opens Log for it; on failure "Your pets and events are still on this phone. Try again when you're online." with "Try again". At start-up while signed in, an unfinished move (`moving_to_household`) is finished before the household opens. After 30 seconds without progress the same message and "Try again" show, and the move still finishes by itself if the connection comes back. "Try again" carries on with the household already created and the same move, never creating a second household. An unfinished move into a household the person isn't in is dropped, keeping the records on the phone for Bring records (T021) (research §4; user's decisions, 2026-12-22). Tests for each. **Covers**: 002-US1-S1, 002-US1-S2, 002-SC-004.
- [x] T020 [US1] Wire it in (depends on T017, T019). In `lib/ui/log/log_screen.dart`, signed out, the menu adds "Share with others" (opening Sign in); signed in, the app bar title is the current household's name, and the menu adds "Household" and "Account"; signed in with no household yet, the phone's own log stays and the menu adds "Start a household" and "Account" (user's decision, 2026-12-22). First pet offers the same items under its form (user's decision, 2026-12-22). Create Household in `lib/ui/household/household_screen.dart` with the name, "Rename" for admins and the owner (`HouseholdRepository.rename`), and the members, each with "Owner", "Admin" or "Member", owner first, then admins, then members, by name. Create Account in `lib/ui/account/account_screen.dart` with "Sign out", which warns "<n> changes haven't been sent yet and will be lost if you sign out now." with "Sign out anyway" and "Cancel" when `unsentChanges` is more than 0, and then shows the phone's own log. In `lib/main.dart`, build the Firebase Auth, Firestore, Google sign-in and Apple sign-in pieces and pass them in; Firestore works again after its cache is cleared, without restarting the app, since a sign-in that fails part way also clears it. Tests in `test/ui/household/household_screen_test.dart`, `test/ui/account/account_screen_test.dart`, `test/ui/household/sharing_screens_test.dart` (the items on Log and First pet) and `test/ui/session/session_test.dart` (Log's title), and the US1 journey test `test/journeys/us1_start_sharing_test.dart`: log signed out, sign in, start a household, find every pet and event once, rename the household. **Covers**: 002-US1-S1, 002-US1-S2, 002-US1-S3, 002-US4-S5, 002-FR-003, 002-FR-011, 002-EC-10, 002-EC-11.
- [x] T021 [US1] Create Bring records in `lib/ui/household/bring_records_screen.dart`, with tests in `test/ui/household/bring_records_screen_test.dart` (depends on T020): shown when someone who already has an account signs in on a phone with pets or events on it, or opens the app signed in with them still on the phone, as after a move T019 dropped; "Bring the pets and events on this phone into" their households or "A new household of my own"; each same-named pet asks "Is your <name> the same pet as <household name>'s <name>?" with "Same pet" or "Different pet"; "Bring them" moves them. Going back opens the household's Log and leaves the records on the phone, and the app asks again at its next start (user's decision, 2026-12-22). An unfinished move is also finished or dropped at sign-in, not only at start-up (research §4). A test signs in a second time on a phone with records and finds the person's households and the moved records. **Covers**: 002-EC-05, 002-EC-06.

**Checkpoint**: MVP. A caregiver can sign in, share their records in a household and keep logging there.

---

## Phase 4: User Story 2 - Bring someone into the household (Priority: P1)

**Goal**: An admin or the owner shows a code, and the other person scans it and joins.

**Independent Test**: Invite a second person, have them join on their own phone, then confirm both see the same pets and events (spec, story 2).

- [x] T022 [US2] Create the Firestore `InviteRepository` in `lib/data/household/invite_repository.dart`, with tests in `test/data/household/invite_repository_test.dart` (depends on T016, T020), and add it to `AppScope` and `lib/main.dart`: `create` writes a pending invite with a `newInviteToken` id and `createdAt` the server's time, `Invite.expiresAt` is its `createdAt` + 15 minutes (user's decision while building T008, 2026-12-09), `watch` follows it to used, cancelled or expired, `cancel` cancels it, and `join(code)` reads the invite (throwing `InviteRefused` with `used`, `cancelled` or `notAnInvite`) and writes the join batch (throwing it with `expired` when the rules refuse a pending invite): the invite used by the caller, their membership as `member` with `inviteId`, their name, and the household in their `people` entry. For someone already in the household, `join` returns it and leaves the invite as it is (user's decision, 2026-12-28). **Covers**: 002-US2-S1, 002-US2-S3, 002-FR-004.
- [x] T023 [US2] Create Invite code in `lib/ui/invite/invite_code_screen.dart`, with tests in `test/ui/invite/invite_code_screen_test.dart` (depends on T022): the QR code (`qr_flutter`) holding the `InviteCode`, "Ask them to scan this with the app", "Cancel invite", and, once the invite is used, cancelled or expired, "This code can't be used any more" in place of the code. When the invite can't be made, "You need to be online to invite someone" with "Try again" (user's decision, 2026-12-28); so that it fails offline, `create` in `lib/data/household/invite_repository.dart` first reads from the server, and `watch` shows an invite as cancelled only once the server has it. **Covers**: 002-FR-004.
- [x] T024 [US2] Create Scan in `lib/ui/invite/scan_screen.dart`, with the camera passed in from `lib/main.dart` as a widget builder that reports scanned text, so tests use a fake scanner. "Scan the code on the other person's phone"; refused camera: "Allow the camera in Settings to scan the code"; text that isn't an invite: "That isn't an invite code"; a camera that can't start for another reason: "The camera couldn't be started. Close this screen and try again." (user's decision, 2026-12-29). Add `NSCameraUsageDescription` to `ios/Runner/Info.plist` (research §15). Tests in `test/ui/invite/scan_screen_test.dart` (depends on T003).
- [x] T041 [US2] In `lib/data/household/record_move.dart`, don't start a move of the phone's records while another is still running into a different household or for someone else, so the same records can't end up in two households, with tests in `test/data/household/record_move_test.dart` (depends on T021; user's decision after Phase 3, 2026-12-28). In place of the second move, Start a household and Bring records say "Your pets and events are already moving into <that household's name>.", then open Log for that household once the first move finishes (user's decision, 2026-12-28); if it fails, "Try again" carries on with the first move (user's decision, 2026-12-29). No household is created for the second. **Covers**: 002-SC-004.
- [x] T025 [US2] Create Join in `lib/ui/invite/join_screen.dart`, with tests in `test/ui/invite/join_screen_test.dart` (depends on T022, T024, T021, T041): a valid code joins straight away; with no records on the phone, Log opens for the household; otherwise "Bring the pets and events on this phone into <household name>" or "Keep them in a household of your own", the same-pet questions as in Bring records, and "Continue", enabled once each is answered, moves them; a refused code shows "This invite has already been used", "This invite was cancelled" or "This invite has expired. Ask for a new one."; joining that fails for another reason shows "You need to be online to join" with "Try again", using the same code (user's decision, 2026-12-28). **Covers**: 002-US2-S1, 002-US2-S3, 002-US2-S4, 002-US2-S5, 002-FR-002.
- [x] T026 [US2] Create Households in `lib/ui/household/households_screen.dart`, opened from the household name in Log's app bar and, in a household with no active pets, in First pet's (user's decision, 2026-12-29), with tests in `test/ui/household/households_screen_test.dart` (depends on T020, T025): the person's households by name with the current one marked, tapping one makes it current and opens Log, and "Join a household", opening Scan then Join. With none: "You're not in a household. Start one or join one.", with "Start a household" and "Join a household". A test in two households finds each one's pets, events and types only while it is current. **Covers**: 002-FR-018, 002-EC-07.
- [x] T027 [US2] Wire inviting and joining in (depends on T023, T025, T026): "Invite someone" on Household for admins and the owner, opening Invite code; "Join a household" on Sign in after a first sign-in and, signed in with no household, in Log's menu and on First pet, next to "Start a household" (user's decision, 2026-12-29), opening Your name, Scan, then Join. The US2 journey test `test/journeys/us2_bring_someone_in_test.dart` runs two clients: the owner invites, the second person signs in, joins and sees every pet and event logged before they joined; the same code then refuses a third person; a person already in a household joins another and keeps the first. **Covers**: 002-US2-S1, 002-US2-S2, 002-US2-S3, 002-FR-005, 002-EC-09.

**Checkpoint**: Stories 1 and 2 work: households can be shared.

---

## Phase 5: User Story 3 - Everyone sees and logs the same record (Priority: P1)

**Goal**: Every member sees each other's events live, with who logged and last edited each one.

**Independent Test**: Have two members log events for the same pet on two phones, then confirm both phones show both events, each marked with who logged it (spec, story 3).

- [ ] T028 [US3] In `lib/ui/history/event_tile.dart` and `lib/ui/history/pet_history_screen.dart`, add "Logged by <name>" and, once edited, "Edited by <name>, <date and time>" (the date and time as "When" shows them; "Edited by <name>" alone while the edit hasn't reached the server, data-model.md), with names from `HouseholdRepository.watchNames` and "Former member" for a uid with no name; signed out, no "Logged by". Tests in `test/ui/history/event_tile_test.dart` and `test/ui/history/pet_history_screen_test.dart` (depends on T027). **Covers**: 002-US3-S1, 002-US3-S3, 002-FR-006, 002-SC-005.
- [ ] T029 [US3] The US3 journey test `test/journeys/us3_shared_record_test.dart`, with two clients on one `FakeFirebaseFirestore` (depends on T028): one logs and the other's history shows it marked with who logged it, without a refresh; an event logged while offline (written to a client whose sync is held, then released) shows the time it happened; one edits the other's event and both show "Edited by"; the summary and gaps on both use both members' events; archiving a pet on one archives it for both. Change `lib/` only where a test shows it's needed. **Covers**: 002-US3-S1, 002-US3-S2, 002-US3-S3, 002-US3-S4, 002-FR-007, 002-FR-008, 002-FR-019, 002-EC-03.
- [ ] T030 [US3] Add "Change name" to Account (`lib/ui/account/account_screen.dart`), using `AccountRepository.rename`, with tests in `test/ui/account/account_screen_test.dart`: the other member's history shows the new name (depends on T028). **Covers**: 002-FR-012.

**Checkpoint**: Stories 1–3 work.

---

## Phase 6: User Story 4 - Decide what each person can do (Priority: P1)

**Goal**: The Owner, Admins and Members each do exactly what their level allows.

**Independent Test**: Give two members different levels, then confirm each one can do exactly what their level allows and is stopped from everything else (spec, story 4).

- [ ] T031 [US4] Add `setRole`, `handOver` and `remove` to `HouseholdRepository` (`lib/data/household/household_repository.dart`), each one batch as `contracts/firestore.md` requires, with tests in `test/data/household/household_repository_test.dart` (depends on T027). **Covers**: 002-US4-S2, 002-US4-S3.
- [ ] T032 [US4] Create Member in `lib/ui/household/member_screen.dart`, opened by tapping a member on Household for those allowed to act on them, with tests in `test/ui/household/member_screen_test.dart` (depends on T031): for the owner, "Make admin" or "Make member", "Hand ownership to <name>" asking "Make <name> the owner? You'll become an admin.", and "Remove from household"; for an admin, on a Member, "Remove from household"; removing asks "Remove <name>? They'll no longer see this household's pets and events.". Actions a level doesn't allow are left out (`Role` from T002). **Covers**: 002-US4-S2, 002-US4-S3, 002-US4-S4, 002-FR-010.
- [ ] T033 [US4] Show a household action the rules refuse (`permission-denied`) as "You can't do that in this household", wherever a screen makes one (pet, event type and event writes return once queued, research §11), through one helper in `lib/ui/common/`, with tests that make the fake refuse a write (depends on T032). The US4 journey test `test/journeys/us4_levels_test.dart` checks, for each level, every action in FR-009 offered or left out. **Covers**: 002-US4-S1, 002-US4-S4, 002-FR-009, 002-FR-010.

**Checkpoint**: Stories 1–4 work.

---

## Phase 7: User Story 5 - Leave or end a household (Priority: P2)

**Goal**: Members leave or are removed, and the owner can delete the household.

**Independent Test**: Remove a member, then confirm they no longer see the household's pets and events, and that the events they logged remain for everyone else (spec, story 5).

- [ ] T034 [US5] Add `leave` to `HouseholdRepository`, throwing `StillOwner` for the owner, and "Leave household" on Household: "Leave <household name>? You'll no longer see its pets and events."; for the owner, "Hand ownership to another member or delete the household first.", with tests in `test/data/household/household_repository_test.dart` and `test/ui/household/household_screen_test.dart` (depends on T032). **Covers**: 002-US5-S1, 002-US5-S4, 002-FR-013, 002-FR-014.
- [ ] T035 [US5] In `lib/ui/session/`, follow `watchMyMembership` for the current household: when it emits null, show "You're no longer in <household name>", then the next household, or Households with none left. Starting a household after that makes a new one, although `create` returns the one already started since signing in. Tests in `test/ui/session/` (depends on T034): a member removed while their phone is offline with an unsent event finds it not added and is told; their events stay, marked with their name, on the other member's phone. **Covers**: 002-US5-S1, 002-US5-S2, 002-EC-02, 002-EC-08.
- [ ] T036 [US5] Create `batch_delete.dart` in `lib/data/household/` and `HouseholdRepository.delete` (research §13: events, pets, custom types, invites and names, then other memberships, then the household, the owner's membership last, in batches of up to 500), and "Delete household" on Household for the owner, asking "Delete <household name>? Its pets and events will be deleted for everyone.". Tests in `test/data/household/` and `test/ui/household/household_screen_test.dart`: a delete interrupted part way and run again finishes; the other member is told they're no longer in it. The US5 journey test `test/journeys/us5_leave_test.dart` (depends on T035). **Covers**: 002-US5-S3, 002-FR-015.

**Checkpoint**: Stories 1–5 work.

---

## Phase 8: User Story 6 - Delete my account (Priority: P2)

**Goal**: A person deletes their account; their events stay, shown as by "Former member".

**Independent Test**: Delete an account, then confirm the person can no longer sign in to it, and that the households they shared are handled as in Story 5 (spec, story 6).

- [ ] T037 [US6] Add `AccountRepository.deleteAccount` (`lib/data/household/account_repository.dart`) as research §13 says: `StillOwner` naming every household the person owns; otherwise sign in again (passed-in function), leave every household, delete their name document in every household in their `people` entry, delete `people/{uid}`, revoke Apple's tokens when signed in with Apple, and delete the Firebase user. Add "Delete account" to Account, asking "Delete your account? You'll leave all your households. Events you logged stay, shown as by a former member."; while they own a household, "You own <household names>. Hand each one to another member or delete it first.". Tests in `test/data/household/account_repository_test.dart` and `test/ui/account/account_screen_test.dart`, and the US6 journey test `test/journeys/us6_delete_account_test.dart`: the other member's history shows "Former member" as logger and last editor, including in a household the person had already left (depends on T036). **Covers**: 002-US6-S1, 002-US6-S2, 002-FR-016.

---

## Phase 9: Finish

- [ ] T038 Write `specs/002-shared-households/untested.md` for the ids a test can't check, each with its reason: `002-SC-001` (installing, signing in and scanning in under 3 minutes needs two people and two phones, quickstart step 2) and `002-SC-002` (10 seconds between real phones over a real network, quickstart step 4), and a partial line for the sign-in sheets of `002-FR-001`, which only run on a phone. Update `CLAUDE.md` *Project state* and *Specs and design docs* (002 implemented), `docs/firebase-setup.md` (the Firestore layout's rules and the camera permission), and `spec.md`'s Status to Implemented. Tick this task, so `check.sh` runs `spec-coverage.sh --strict` on 002.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: T001, merged first so CI builds with the new plugins.
- **Harness**: dev-workflow T018 (`spec-coverage.sh` reads rules test names) before T006.
- **Foundational (Phase 2)**: depends on T001; blocks every screen. The rules (T006–T009) and the domain types (T002–T005, T039) can go in either order.
- **US1 (Phase 3)**: depends on Phase 2. T020 is the first commit that changes what testers see.
- **US2 (Phase 4)**: depends on T020 and T021.
- **US3 (Phase 5)**: depends on T027.
- **US4 (Phase 6)**: depends on T027.
- **US5 (Phase 7)**: depends on T032.
- **US6 (Phase 8)**: depends on T036.
- **Finish (Phase 9)**: after all stories.

### Task chain

```text
T001 → T002, T003, T004, T006 [P]
T002 + T003 → T011;  T004 → T013;  T005 → T014;  T039 → T012
dev-workflow T018 → T006 → T007, T008, T009
T010 → T012 → T013 → T014;  T011 → T015;  T012..T015 → T016
T016 → T017;  T015 → T018;  T016 + T018 → T019;  T017 + T019 → T020 → T021
T020 → T022 → T023;  T003 → T024;  T021 → T041;  T022 + T024 + T041 → T025;  T025 → T026;  T023 + T025 + T026 → T027
T027 → T028 → T029, T030
T027 → T031 → T032 → T033
T032 → T034 → T035 → T036 → T037 → T038
```

### Within each task

- The failing test comes first, then the code, in the same commit.
- Each new file in `lib/` gets its test in the same commit, or coverage (`scripts/coverage.sh`) fails.
- Files under 300 lines and functions under 40 (`tool/size_check.dart`): split widgets and repositories rather than adding baseline entries.
- A task that adds a rules path adds its allow and deny tests in the same commit.

## Parallel Opportunities

- T002, T003, T004 and T006 touch different files and can be done in any order after T001.
- T007, T008 and T009 can be done in any order after T006, one at a time, since they share `firestore.rules` and `firestore-tests/rules.test.js`.
- In Phase 4, T023 and T024 are independent of each other.
- Phases 5 and 6 both start from T027.

## Implementation Strategy

- **MVP**: Phases 1–3. A caregiver signs in and keeps logging in a household that holds everything from their phone.
- Then add stories in order, each phase merged as its own pull request: sharing (US2), the shared record (US3), levels (US4), leaving (US5), deleting an account (US6).
