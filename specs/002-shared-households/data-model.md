# Data Model: Shared Households

Entities from the spec's Key Entities, as Firestore documents and Dart types. Pets, events and event types keep spec 001's fields and rules (`specs/001-medical-event-log/data-model.md`) and gain the fields below. Who may read and change each document is in `contracts/firestore.md`. Decisions behind the model are in `research.md`.

## Firestore layout

```text
people/{uid}                          Person: private to that person
households/{householdId}              Household
  members/{uid}                       Membership
  names/{uid}                         a member's name, kept after they leave
  invites/{token}                     Invite
  pets/{petId}                        Pet (001)
  eventTypes/{typeId}                 custom Event type (001)
  events/{eventId}                    Event (001)
```

Times are Firestore `Timestamp`s, UTC. Ids made on the phone are UUID v4 strings, as in spec 001.

## Person: `people/{uid}`

| Field | Type | Rules |
|-------|------|-------|
| `displayName` | String | Required; trimmed; 1–40 characters as the app counts them (001 D-001) and at most 400 UTF-16 code units (research §7); starts as the sign-in account's name, trimmed and cut at whole characters to 40 characters and 400 UTF-16 code units, or "Me" when the account has none (user's decision while building T015, 2026-12-14) |
| `households` | List<String> | Every household id the person has created or joined; only ever added to (research §8) |

- `uid` is the Firebase Auth user id.
- Created by the first sign-in, with no households, deleted when the account is deleted (FR-016).

## Household: `households/{householdId}`

| Field | Type | Rules |
|-------|------|-------|
| `name` | String | Required; trimmed; 1–40 characters. Starts as "{displayName}'s household", cut at whole characters to 40 characters and 400 UTF-16 code units (research §7) |
| `ownerId` | String | The uid of the one owner (FR-014) |
| `createdAt` | Timestamp | Set when created |

- `householdId` is a UUID made on the phone.
- States: **exists** → **deleted** by the owner (FR-015), with every document under it.

## Membership: `households/{h}/members/{uid}`

| Field | Type | Rules |
|-------|------|-------|
| `role` | String | `owner`, `admin` or `member` (FR-009) |
| `joinedAt` | Timestamp | `request.time` when created, written as the server's time (user's decision while building T008, 2026-12-09) |
| `inviteId` | String? | The invite used to join; absent for the household's creator |

- Exactly one membership has `role: owner`, and its uid is the household's `ownerId`.
- States: **member** ⇄ **admin** (owner's choice), either → **owner** by handover (the former owner becomes **admin**), and **removed** (deleted) when they leave or are removed. The owner can't leave (FR-014).

## Name: `households/{h}/names/{uid}`

| Field | Type | Rules |
|-------|------|-------|
| `displayName` | String | A copy of the person's `displayName` |

- Created with the membership, updated when the person changes their name while a member, and kept when they leave or are removed (FR-013). Deleted only when the person deletes their account (FR-016) or the household is deleted.
- An event whose `loggedBy` or `editedBy` has no name document is shown as by "Former member".

## Invite: `households/{h}/invites/{token}`

| Field | Type | Rules |
|-------|------|-------|
| `createdBy` | String | The admin's or owner's uid |
| `createdAt` | Timestamp | `request.time` when created, written as the server's time; the invite expires 15 minutes after it. A client can't write the server's time plus 15 minutes, so no expiry is stored (user's decision while building T008, 2026-12-09) |
| `status` | String | `pending`, `used` or `cancelled` |
| `usedBy` | String? | The joiner's uid once used |

- `token` is 128 random bits, base64url (research §6).
- States: **pending** → **used** (once, by joining) or **cancelled** (by an admin or the owner). A pending invite 15 minutes or more after its `createdAt` is **expired**. Its document isn't changed, but joining with it is refused.
- The QR code holds `pht-join:{householdId}:{token}`.

## Pet: `households/{h}/pets/{petId}`

Spec 001's fields (`name`, `species`, `archived`, `createdAt`), unchanged. `petId` is the pet's id from the phone when moved there (research §4).

## Event type: `households/{h}/eventTypes/{typeId}`

Custom types only, as in spec 001: `name`, `matchKey`, `removed`. `typeId` is `c_` + base64url of the match key's SHA-256 (research §5). Built-in types stay in code.

## Event: `households/{h}/events/{eventId}`

Spec 001's fields (`petId`, `typeId`, `occurredAt`, `details`, `note`, `createdAt`, `updatedAt`), plus:

| Field | Type | Rules |
|-------|------|-------|
| `loggedBy` | String | The uid of the member who logged it, or who moved it there from their phone (research §4) |
| `editedBy` | String? | The uid of the member who last edited it; absent until it is edited (FR-006) |
| `editedAt` | Timestamp? | When it was last edited, written as the server's time (`request.time`), so a phone clock that runs fast can't make the rules refuse the edit; set with `editedBy`. Until the edit reaches the server, the editing phone reads it as null (user's decision while building T014, 2026-12-11) |

- A pet's events are listed as in spec 001 (001 D-004).
- Time between events and frequency (001 `frequency.dart`) use every member's events together (FR-008).

## On the phone

The SQLite `settings` table (001) gains these keys:

| Key | Value |
|-----|-------|
| `current_household_id` | The household the app shows while signed in (FR-018); when it is absent or one the person isn't in, their first household by name, which is then saved here |
| `last_logged_pet_id:{householdId}` | The pet most recently logged for in that household (001 research §9) |
| `moving_to_household` | The household the phone's records are being moved into, until the move has finished or is dropped because the signed-in person isn't in that household (research §4) |
| `moving_same_pets` | The pets answered "same pet" in that move, as a JSON object of phone pet ids to household pet ids; absent when there are none, and removed with `moving_to_household` (user's decision while building T016, 2026-12-22) |

The SQLite pets, events and custom types are deleted once they have been moved into a household. 001's `last_logged_pet_id` key stays for logging while signed out.

## Dart types

In `lib/domain/`, pure Dart like 001's:
- `Person` (`uid`, `displayName`), `Household` (`id`, `name`, `ownerId`), `Membership` (`uid`, `role`), `Member` (`uid`, `displayName`, `role`: a membership with its name, for the members list, FR-011), `Role` (`owner`, `admin`, `member`) with what each level may do (FR-009), and `Invite` (`token`, `householdId`, `expiresAt`, `status`), whose `expiresAt` is the document's `createdAt` + 15 minutes.
- `MedicalEvent` gains `loggedBy`, `editedBy` and `editedAt`, null for events stored on the phone.
- `customTypeId(matchKey)` (research §5) and `InviteCode` parsing and writing of `pht-join:` codes.

In `lib/data/repositories.dart`, beside `SignedIn` (`contracts/repositories.md`; the errors are in `lib/data/repository_errors.dart`):
- `SamePetQuestion` (`phonePetId`, `phonePetName`, `householdPetId`, `householdPetName`): one of the phone's pets with the same name as a household pet, asked about when bringing records (Clarifications 2026-11-29).
