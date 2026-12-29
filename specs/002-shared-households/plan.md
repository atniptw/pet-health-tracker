# Implementation Plan: Shared Households

**Branch**: `002-shared-households` | **Date**: 2026-11-29 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/002-shared-households/spec.md`

## Summary

People who look after the same pets sign in with Google (or Apple on iOS) and share them in a household. Signing in for the first time creates a household that holds everything already logged on the phone, or joins one in person by scanning a code on an admin's or the owner's phone. Every member sees and logs the same pets and events live, with who logged and last edited each one. The Owner, Admins and Members can each do what FR-009 allows and nothing more. Members can leave or be removed, the owner can delete the household, and anyone can delete their account, leaving their events shown as by "Former member".

A household's records live in Cloud Firestore with offline persistence. Signed-in screens read Firestore implementations of spec 001's repository interfaces, so the screens stay as they are. With no Cloud Functions on the free plan, `firestore.rules` enforces every permission, and changes that are only valid together (creating a household, joining, handing over) are single batches the rules check as a whole. Details in `research.md`.

## Technical Context

**Language/Version**: Dart 3.13 (SDK `^3.13.4`), Flutter 3.47.5 stable

**Primary Dependencies**: Spec 001's (Flutter Material 3, `sqflite`, `uuid`, `intl`, `path`, `characters`, `firebase_core` raised to 5.x, `firebase_crashlytics` raised to 6.x), plus `firebase_auth` 7.x, `cloud_firestore` 7.x, `google_sign_in` 7.x, `qr_flutter` 4.x, `mobile_scanner` 7.x and `crypto` 3.x (research §5). Dev: `fake_cloud_firestore` 4.x and `firebase_auth_mocks` 0.16.x (research §14).

**Storage**: Cloud Firestore for households while signed in (`data-model.md`, rules in `contracts/firestore.md`); spec 001's SQLite for logging while signed out and for the phone's settings.

**Testing**: `flutter_test` unit, widget and per-story journey tests in `test/`, with the Firestore repositories on `fake_cloud_firestore`, run through `scripts/test.sh`. Rules tests in `firestore-tests/rules.test.js` on the Firestore emulator, with an allow and a deny test for each line of `contracts/firestore.md`. The Android integration smoke test stays signed out. Test names carry the spec's ids (`scripts/spec-coverage.sh`).

**Target Platform**: iOS 15+ and Android phones, at the project's existing minimum OS versions

**Project Type**: Mobile app (Flutter, single package) with Firestore and Firebase Auth

**Performance Goals**: Another member's event appears within 10 seconds while both phones are online (SC-002); joining takes under 3 minutes from installing (SC-001)

**Constraints**: Free Spark plan, so no Cloud Functions (`docs/firebase-setup.md`); logging works offline while signed in, with events sent once online; nothing lost or duplicated moving records into a household (SC-004); 100% line coverage, 300 lines per file and 40 per function in `lib/`

**Scale/Scope**: Households of about 2 to 10 members (spec Assumptions), a few households per person, hundreds to a few thousand events each; 11 new screens and changes to Log, Pet history and Event (`contracts/screens.md`)

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-checked after Phase 1 design.*

| Principle | Check | Status |
|-----------|-------|--------|
| I. Fast medical event logging | Logging stays two taps from the Log screen while signed in, and works offline. Signing in is offered from the menu, never in the way of logging. Only households, members, names and invites are added. | Pass |
| II. Only what was asked | Every screen, rule and field traces to a story, FR or edge case, or to the three answers recorded under Clarifications 2026-11-29. The default household name, the display name's starting value and how same-named pets are matched are plan choices listed in `research.md` for the user to review. No vet view (spec 003). | Pass |
| III. Every commit ships (rebuild period) | Deploys are off, so rules changes deploy nothing until the user turns them back on. Each task builds and passes `check.sh`. Rules land before the code that needs them, and the "Share with others" menu item appears only in the task that makes starting a household work end to end, so testers never see a half-wired sign-in. Test data in Firestore needn't stay compatible (no production release). Built from the specs alone, without reading `pre-rebuild` or the parked branches from before the rebuild. | Pass |
| IV. Tests with every behavior change | Each task brings unit, repository or widget tests, written first where practical. Every rules path and action gets allow and deny tests in `firestore-tests/`. | Pass |
| V. Checks are never bypassed | Plugin calls that can't run in tests are passed in from `lib/main.dart`, so coverage stays at 100% without new exclusions. Files and functions stay under the size limits, with no baseline entries added. Commits go through the review gate. | Pass |

**Post-design re-check**: Pass. The design adds Firestore paths, each with its rules contract line and tests. It adds no generated code in `lib/` and no screens beyond the spec's stories and clarifications.

## Project Structure

### Documentation (this feature)

```text
specs/002-shared-households/
├── spec.md
├── plan.md              # this file
├── research.md          # decisions
├── data-model.md        # Firestore documents, phone settings, Dart types
├── quickstart.md        # how to check it works
├── contracts/
│   ├── firestore.md     # what the rules allow, path by path
│   ├── repositories.md  # data interfaces the screens use
│   └── screens.md       # what each screen shows and does
├── checklists/requirements.md
└── tasks.md             # written by /speckit-tasks
```

### Source Code (repository root)

```text
lib/
├── main.dart                       # also: Firebase Auth, Firestore, Google and Apple sign-in, camera, passed in
├── app.dart                        # MaterialApp and the start screen, on the repositories `session/` gives
├── domain/
│   ├── person.dart                 # Person
│   ├── household.dart              # Household, Membership, Member, Role and what each level may do
│   ├── invite.dart                 # Invite, InviteCode (pht-join: codes)
│   ├── custom_type_id.dart         # household ids for custom types (research §5)
│   └── medical_event.dart          # gains loggedBy, editedBy, editedAt
├── data/
│   ├── repositories.dart           # gains AccountRepository, HouseholdRepository, InviteRepository
│   ├── repository_errors.dart      # what the repositories throw
│   ├── local/                      # 001's, plus the new settings keys, and the phone's records read and deleted as a whole
│   └── household/
│       ├── paths.dart              # document paths and field names
│       ├── documents.dart          # households, pets and events as Firestore documents
│       ├── household_log.dart      # a household's pets, event types and events, opened together
│       ├── household_pet_repository.dart
│       ├── household_event_type_repository.dart
│       ├── household_event_repository.dart
│       ├── account_repository.dart
│       ├── household_repository.dart
│       ├── my_households.dart      # following the households a person is in
│       ├── membership.dart         # being in a household: the check, and the writes that add someone
│       ├── refused_reads.dart      # a read the rules refuse, as no longer a member
│       ├── invite_repository.dart
│       ├── record_move.dart        # moving the phone's records in (research §4)
│       └── batch_delete.dart       # household and account deletion (research §13)
└── ui/
    ├── app_scope.dart              # gains the account, household and invite repositories, the camera, whether someone is signed in, the current household, whether the phone has records, and whether to ask where they go
    ├── session/                    # signed in or out, current household, removal notice
    ├── account/                    # Sign in, Your name, Account
    ├── household/                  # Households, Household, Member, Start a household, Bring records, and which of the sharing screens Log and First pet offer
    ├── invite/                     # Invite code, Scan, Join
    └── history/                    # event tiles gain "Logged by" and "Edited by"

test/
├── domain/                         # new types
├── data/household/                 # repositories on fake_cloud_firestore and firebase_auth_mocks
├── ui/                             # widget tests per new screen
├── journeys/                       # one test per story
└── support/                        # fake sign-in, fake scanner, two-member helpers

firestore.rules                     # contracts/firestore.md
firestore-tests/rules.test.js       # allow and deny tests per contract line
ios/Runner/Info.plist               # NSCameraUsageDescription
```

**Structure Decision**: One Flutter package, as in spec 001. `domain/` stays pure Dart, the Firestore code goes in `data/household/` beside `data/local/`, and the screens are grouped by area under `ui/`. Tests mirror these folders.

## Docs this feature keeps true

- `CLAUDE.md` *Project state*: the Firestore rules no longer deny every read and write, and signing in shares pets in a household. *Specs and design docs*: 002 has its plan, data model and tasks, and once built is implemented.
- `docs/firebase-setup.md`: the Firestore layout's rules and the camera permission.
- `specs/002-shared-households/tasks.md`: each task ticked in its own commit.

## Complexity Tracking

No constitution violations to justify.
