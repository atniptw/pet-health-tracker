# Contract: Firestore rules

What `firestore.rules` allows, path by path. Everything not listed is denied (FR-010, FR-017). Each line gets an allow test and a deny test in `firestore-tests/rules.test.js` (constitution IV).

Terms:
- **signed in**: `request.auth != null`. Every rule below requires it.
- **member of h**: `households/{h}/members/{request.auth.uid}` exists. **Admin** means its role is `admin` or `owner`. **Owner** means its role is `owner`.
- **valid name**: a string of 1–400 by `string.size()`. The app checks 1–40 user-perceived characters (001 D-001), which rules can't count, and also at most 400 UTF-16 code units, so the rules accept every name the app saves (research §7).

## `people/{uid}`

| Action | Allowed when |
|--------|--------------|
| read | `uid` is the caller |
| create, update | `uid` is the caller; `displayName` is a valid name; `households` is a list; on update, no household removed from it |
| delete | `uid` is the caller |

## `households/{h}`

| Action | Allowed when |
|--------|--------------|
| read | member of h |
| create | `ownerId` is the caller; valid `name`; in the same batch the caller's membership is created with role `owner` (`existsAfter`) |
| update | admin of h, changing only `name` to a valid name (FR-003); or owner of h, changing only `ownerId` to another member, with that member's role becoming `owner` and the caller's becoming `admin` in the same batch (handover, FR-014) |
| delete | owner of h (FR-015; the app deletes what is under it first, research §13) |

## `households/{h}/members/{uid}`

| Action | Allowed when |
|--------|--------------|
| read | member of h |
| create | only `role`, `joinedAt` and, for a joiner, `inviteId`, with `joinedAt` `request.time` (user's decision while building T008, 2026-12-09). As the household's creator: `uid` is the caller, role `owner`, and the household is created in the same batch with `ownerId` the caller. As a joiner: `uid` is the caller, not already a member, role `member`, `inviteId` names an invite in h that is `pending` before the batch, less than 15 minutes after its `createdAt`, and `used` by the caller after it (FR-004) |
| update | owner of h, changing another member's role between `member` and `admin` (FR-009); or as part of a handover (see the household's update) |
| delete | the caller's own membership, if not the owner (leave, FR-013, FR-014); an admin removing a `member` (FR-013); the owner removing anyone but themself (FR-013); the owner deleting their own membership after the household document is gone (research §13) |

## `households/{h}/names/{uid}`

| Action | Allowed when |
|--------|--------------|
| read | member of h |
| create | `uid` is the caller; valid `displayName`; the caller is a member of h after the batch |
| update | `uid` is the caller, a member of h after the batch (so a former member who is invited back can rewrite it while joining); valid `displayName` (FR-012) |
| delete | `uid` is the caller, whether or not still a member (account deletion, FR-016); or owner of h (household deletion) |

## `households/{h}/invites/{token}`

| Action | Allowed when |
|--------|--------------|
| get | signed in (only someone holding the token can name the document) |
| list | admin of h |
| create | admin of h; `createdBy` is the caller; `status` `pending`; `createdAt` is `request.time`; no `expiresAt` (the invite expires 15 minutes after `createdAt`, user's decision while building T008, 2026-12-09) |
| update | admin of h, changing `status` from `pending` to `cancelled` (FR-004); or a joiner, changing only `status` from `pending` to `used` and `usedBy` to themself, less than 15 minutes after `createdAt`, with their membership created in the same batch |
| delete | owner of h (household deletion) |

## `households/{h}/pets/{petId}`

| Action | Allowed when |
|--------|--------------|
| read | member of h |
| create, update | member of h; valid `name`; `species` one of `dog`, `cat`, `other`; `archived` a bool (FR-009 Member) |
| delete | owner of h (household deletion) |

## `households/{h}/eventTypes/{typeId}`

| Action | Allowed when |
|--------|--------------|
| read | member of h |
| create, update | member of h; valid `name`; `matchKey` a string; `removed` a bool (FR-009 Member) |
| delete | owner of h (household deletion) |

## `households/{h}/events/{eventId}`

| Action | Allowed when |
|--------|--------------|
| read | member of h |
| create | member of h; `loggedBy` is the caller; `petId` and `typeId` strings; `occurredAt`, `createdAt` and `updatedAt` timestamps; `details` a map; `note` absent, null or a string of up to 10,000 by `string.size()` (the app checks 1000 characters and 10,000 UTF-16 code units, research §7); no `editedBy` or `editedAt` |
| update | member of h; `loggedBy` and `createdAt` unchanged; `editedBy` is the caller and `editedAt` a timestamp no later than `request.time`; the other fields as on create (FR-006, FR-009). Or unchanged data, so moving the phone's records again is allowed (research §4) |
| delete | member of h (FR-009 Member) |

## Indexes

None beyond Firestore's single-field indexes: a pet's events are queried by `petId` and sorted on the phone, as spec 001's repositories sort them.
