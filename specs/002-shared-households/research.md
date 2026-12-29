# Research: Shared Households

Decisions for `plan.md`. The stack is fixed (Flutter + Firebase, the existing project `pet-health-tracker-2eed5`, bundle IDs, signing and CI), and the Firebase project stays on the free Spark plan, so nothing may need Cloud Functions (`docs/firebase-setup.md`). Everything below is what this feature needs on top of spec 001.

## 1. Where a household's records live

- **Decision**: Cloud Firestore, with its offline persistence on (the default on iOS and Android). Each household is a document with its pets, events, custom event types, members, names and invites in subcollections (`data-model.md`). Signed-in screens read Firestore implementations of spec 001's `PetRepository`, `EventTypeRepository` and `EventRepository`; signed out, the app keeps using the SQLite ones.
- **Rationale**: Members must see each other's events without refreshing, within 10 seconds (FR-007, SC-002), and log offline with the events sent once online (story 3 scenario 2). Firestore's snapshot listeners and its queued offline writes do both. Spec 001 made the repositories interfaces for this, and its screens already handle the repositories changing under them (001 T036, T041), which is what switching household or signing in does.
- **Alternatives considered**:
  - *Keep SQLite as the store and sync it to Firestore*: two copies to keep in step, with conflict handling the SDK already does.
  - *Realtime Database*: weaker queries and rules for a model with roles per household.

## 2. Enforcing permissions without a server

- **Decision**: Every rule in FR-009, FR-010, FR-013, FR-014 and FR-017 is enforced by `firestore.rules`, reading the caller's membership document (`members/{uid}`) in the household. Changes that touch several documents (creating a household, joining, handing over ownership) are single batched writes, and the rules check the batch as a whole with `getAfter` and `existsAfter`. Moving records in takes as many batches as they need (§4). The app hides what a level doesn't allow (FR-010) from the same membership document.
- **Rationale**: Cloud Functions needs the paid Blaze plan. Rules see the result of a whole batch, so a step that is only valid together with another (an invite marked used and a new membership) can be required to happen together.
- **Alternatives considered**: *Cloud Functions or another server* for joins and deletes: ruled out by cost.

## 3. Signing in

- **Decision**: `firebase_auth` 7.x. Google through `google_sign_in` 7.x on both platforms, passing its ID token to `GoogleAuthProvider.credential`. Apple through `FirebaseAuth.signInWithProvider(AppleAuthProvider())`, offered on iOS only (FR-001), asking Apple for the person's name, which fills in Your name (FR-012). No other providers.
- **Rationale**: Both providers are already set up in the Firebase project and the iOS app (`GIDClientID`, the reversed client id URL scheme and the Sign in with Apple entitlement). `firebase_auth` does Apple sign-in natively, so no separate Apple package is needed, and it also revokes Apple's tokens on account deletion (§13).
- **Alternatives considered**: `sign_in_with_apple`: an extra dependency for what `firebase_auth` does.

## 4. Moving the phone's records into a household

- **Decision**: Pets and events keep their ids (UUIDs made on the phone, 001 research §3). Custom event types are given household ids (§5), and their events are pointed at them. The records are written with `set` in batches of up to 500, each awaited until the server has committed it. The phone's SQLite records are deleted only after every batch has committed. A setting on the phone (`moving_to_household`) records the move from its first batch, and the app finishes an unfinished move the next time it starts signed in or the person signs in, before showing the household. The "same pet" answers are saved with it (`moving_same_pets`), and a resumed move uses the ones it started with. A resumed move first reads from the server which of its pets and events have arrived, whoever was signed in when they were moved, and writes only the others (user's decisions while building T016, 2026-12-22).
- **Rationale**: SC-004: nothing lost or duplicated. Writing by id means a record sent twice is still one document. Skipping what has arrived keeps the changes members have made to it since, and the rules would refuse the whole batch if it set an event someone has edited. Keeping the SQLite records until the server has them means a failure part way leaves them on the phone to send again. Signing in needs the network anyway, so the first move normally completes at once.
- **When a move doesn't finish** (user's decisions, 2026-12-22):
  - Trying again after the household was created but the move failed carries on into that household, and never creates a second one. If the app closed before the move began, the records are still on the phone and Bring records asks where they go.
  - A batch waits for as long as the phone is offline, without failing. After 30 seconds without progress, the app says the pets and events are still on the phone and offers "Try again", which carries on with the same move. If the connection comes back first, the move finishes without it. A move the app was closed in the middle of is finished before the household opens, so the person can't log until they are online.
  - An unfinished move into a household the signed-in person isn't in, because they were removed, it was deleted or someone else signed in, is dropped, with its "same pet" answers. Every record is still on the phone, and Bring records asks where they go, if the person is in a household. The person can go back from it without moving them (user's decision, 2026-12-22). Records that had arrived in the first household stay there too.
  - While a move is running, another into a different household or for someone else doesn't start, since both would send the same records. The app says which household the records are already moving into for as long as that move runs, and opens it once it finishes (user's decision, 2026-12-28). If it fails, "Try again" carries on with that first move, not the second, so that records which had arrived aren't sent to another household too (user's decision while building T041, 2026-12-29).
- **Same-named pets** (Clarifications 2026-11-29): when the person brings their records into a household they join, each of their pets whose name matches a household pet's, trimmed and ignoring case (001 D-003), is shown with a choice: the same pet, whose events then get the household pet's id, or a different pet, added as it is.
- **Signing in again on a phone with records** (Clarifications 2026-11-29): someone who already has an account picks one of their households, or a new one of their own, and same-named pets are handled as above.
- **Custom types that already exist in the household**: a phone type whose match key (001 research §7) equals a household type's becomes that type, as typing the name would (001 data model), so one the household had removed is back on its list. A type removed on the phone moves too, since its past events show its name: it stays removed, and leaves a matching household type as it is. Built-in types have the same ids everywhere.

## 5. Ids of custom event types in a household

- **Decision**: A household's custom type has the id `c_` followed by the base64url encoding (no padding) of the SHA-256 of its match key's UTF-8 bytes (user's decision while building T004, 2026-11-30).
- **Rationale**: Match keys are unique within a household (001 data model). Two members who type the same new name, offline at the same time, then write the same document rather than two types with one name. A separate uniqueness document checked by the rules would instead make the second member's whole batch fail when it syncs, losing the event logged with it (SC-004). The encoding keeps `/` and other characters out of the document id, and every id is 45 bytes, well under Firestore's 1,500-byte id limit.
- **Alternatives considered**: *UUIDs, as on the phone*: duplicate types after simultaneous offline logging. *The base64url of the match key itself*: one user-perceived character can hold any number of accent marks, so a 40-character name can make an id over 1,500 bytes, and the batch with that type and its event would fail.

## 6. Invites

- **Decision**: An invite is a document `households/{h}/invites/{token}`, where the token is 128 random bits (base64url) from `Random.secure()`. The inviter's phone shows a QR code holding `pht-join:{householdId}:{token}`, drawn with `qr_flutter`, and the joining phone scans it with `mobile_scanner`. Joining is one batch: the invite marked `used` with the joiner's uid, their membership as a Member, their name in the household and the household added to their own list. The rules fix the invite's `createdAt` as `request.time` when it is created, and allow joining only while the invite is pending and `request.time` is less than 15 minutes after its `createdAt` (spec Assumptions). No expiry is stored, since a client can write the server's time but not the server's time plus 15 minutes (user's decision while building T008, 2026-12-09). An admin or the owner can cancel a pending invite. An invite can be read by its id, but not listed except by admins and the owner, so only someone holding the code can find it. Someone who scans a code for a household they are already in, whatever state its invite is in, opens that household, and the invite stays as it is (user's decision while building T022, 2026-12-28). Anyone else reads the invite first, to say why a used or cancelled code is refused (story 2 scenario 3). The rules decide whether it has expired, by the server's time: a join they refuse while the invite is still pending is reported as expired. The household itself, and its pets, can be read only once they are a member, so the choices about the phone's records (FR-002, Clarifications 2026-11-29) come straight after the join batch and before the records move. If the app closes in between, the records are still on the phone, and the person is asked again at the next start as for signing in again with records (§4).
- **Rationale**: FR-004 asks for in-person, one-time, expiring, cancellable invites without a link. The code is only ever drawn on the inviter's screen and read by the app's own scanner. There is no deep link or share action, and the 15 minutes leave little time to pass a photo of it on. 128 random bits can't be guessed.
- **Alternatives considered**: *A short numeric code typed in*: guessable, and it can be read out over the phone, which FR-004 rules out.

## 7. Lengths the rules check

- **Decision**: The app checks names as spec 001 does, 1–40 user-perceived characters (001 D-001), and notes up to 1000. The rules check a bound they can count: a name is a string of 1–400 and a note up to 10,000 by `string.size()`, which counts UTF-16 code units. The app also refuses a name over 400 or a note over 10,000 UTF-16 code units, with 001's length error, and its name and note fields stop typing there (user's decisions while building T004, 2026-11-30, and T039, 2026-12-01). The default household name keeps within 400 too (T040).
- **Rationale**: Rules can't count user-perceived characters, and one can be many UTF-16 code units: 40 family emoji are 440. With the app checking the rules' bound too, the rules accept every name and note the app saves, so no event or pet is refused when it syncs (SC-004), while still capping what a modified client could store.

## 8. Names, and "Former member"

- **Decision**: A person's display name (FR-012) is stored in their own `people/{uid}` document and copied to `households/{h}/names/{uid}` in each household they join. Members read names from there. A name document stays when its person leaves or is removed, so their events still show their name (FR-013). The person's `people` document keeps the list of every household they have joined. Deleting the account deletes their name document in each of those households, and wherever an event's `loggedBy` or `editedBy` has no name document, the app shows "Former member" (FR-016). Changing one's name updates every name document in the households they still belong to. The name is filled in from the sign-in account at first sign-in, and the person can change it before continuing.
- **Rationale**: Names must outlive membership but disappear with the account. Rules can let a person delete their own name document in any household, including one they have left, without letting anyone else touch it.

## 9. Permission levels

- **Decision**: `members/{uid}.role` is `owner`, `admin` or `member`, and the household's `ownerId` names the one owner (FR-014). The rules allow each change listed in `contracts/firestore.md` and nothing else. Handing over ownership is one batch: `ownerId` changed, the new owner's role set to `owner` and the former owner's to `admin`. The rules check that all three change together.
- **Rationale**: FR-009's table maps directly onto rule conditions. Keeping `ownerId` on the household lets the rules check "exactly one owner" with one read.

## 10. The household a person is in

- **Decision**: The current household's id is a setting on the phone (`current_household_id`), and so is the last logged pet for each household (`last_logged_pet_id:{householdId}`, replacing 001's single key while signed in). The app bar always shows the current household's name (FR-018). Someone in more than one household switches between them from it.
- **Rationale**: Which household a phone shows is a choice made on that phone. Spec 001 keeps the last logged pet on the phone too.

## 11. Live updates, offline, and removal

- **Decision**: Screens read snapshot listeners, so other members' changes arrive without refreshing. Offline writes queue in Firestore's local cache and are sent when the phone is back online. Events keep the `occurredAt` the person chose (story 3 scenario 2). The app also listens to the person's own membership document in the current household. When it disappears (they were removed, or the household was deleted), the app tells them they no longer belong to the household and moves them to another household, or asks them to create or join one if it was their only one (edge cases). Writes that were queued for it are then rejected by the rules and dropped from the cache, so they are not added (edge case).
- **Waiting for the server**: saving a pet, event type or event returns once Firestore has queued the write, without waiting for the server, so it works offline, and its checks (an archived pet, the event's current pet) read what the phone already has; a write the rules later refuse is undone in the cache by Firestore and reported as a failed save, without the record's text. Household actions (renaming, levels, invites, removing, leaving, deleting) wait for the server, so a refusal shows on the screen that made it (user's decision while building T012, 2026-12-11).
- **Concurrent edits**: the last write to reach the server wins, Firestore's default, and every phone's listener then shows that version (edge case).

## 12. Signing out

- **Decision**: Before signing out, the app counts the current person's events still waiting to be sent (`hasPendingWrites` in the cached snapshot's metadata). If there are any, it says how many would be lost and signs out only if they confirm (Clarifications 2026-11-29). Signing out then signs out of Firebase and Google, terminates Firestore and clears its local cache, so the household's records are no longer on the phone (edge case), and the app goes back to the SQLite log. The app keeps using Firestore without a restart: `cloud_firestore`'s plugin drops its native instance when it is terminated and starts a new one at the next call. Writes on their way when the cache is cleared are never answered, so creating a household or moving records after signing in again starts afresh instead of joining what was running.
- **Rationale**: Clearing the cache is what makes "no longer shown on that phone" hold. Queued writes left behind would otherwise be sent when someone else signs in on that phone.

## 13. Deleting a household and deleting an account

- **Decision**: Both are done by the app, in batches of up to 500 deletes, each awaited:
  - **Household** (owner, FR-015): events, pets, custom types, invites and names, then the other members' memberships, then the household document, and the owner's own membership last, since the rules need it to allow the earlier deletes. A failure part way leaves the household listed for the owner, and deleting it again carries on.
  - **Account** (FR-016): refused while the person owns any household, naming each one, until they hand it over or delete it (FR-014, story 6 scenario 2). Then they leave every other household, delete their name document in every household they have joined, delete their `people` document, revoke Apple's tokens if they signed in with Apple (`revokeTokenWithAuthorizationCode` after signing in with Apple again), and delete the Firebase user. Firebase requires a recent sign-in to delete a user, so the app asks them to sign in again first.
- **Rationale**: There is no server to do it. The order keeps every step allowed by the rules.

## 14. Testing

- **Decision**:
  - The Firestore repositories run against `fake_cloud_firestore` 4.x, and sign-in against `firebase_auth_mocks` 0.16, both dev dependencies, in `test/data/household/`.
  - `firestore.rules` is tested in `firestore-tests/rules.test.js` on the emulator, with an allow test and a deny test for every path and action in `contracts/firestore.md` (constitution IV).
  - The calls that only work on a real phone (the Google and Apple sign-in sheets, the camera) are passed into the app from `lib/main.dart` as functions, as the clock is in spec 001, so the rest of `lib/` keeps 100% coverage.
  - The Android integration smoke test stays signed out.
  - These packages need `firebase_core` 5.x, so `firebase_core` goes to 5.x and `firebase_crashlytics` to 6.x with them (user's decision while building T001).
- **Rationale**: `fake_cloud_firestore` gives real query and listener behavior without the platform channel, but doesn't apply rules, so the rules get their own emulator tests. Google's and Apple's sign-in sheets can't run unattended in CI.

## 15. Platform setup

- **Decision**: `NSCameraUsageDescription` in `ios/Runner/Info.plist` for scanning invites. `mobile_scanner` declares Android's camera permission itself. No other platform change: Google and Apple sign-in are already configured (`docs/firebase-setup.md`).

## Choices for the user to review

These are left to the plan by the spec, and recorded here rather than asked:
- A new household is named "{display name}'s household", which the owner can change (story 1 scenario 3).
- The display name starts as the sign-in account's name, and the person can change it before continuing (§8).
- Same-named pets are matched by trimmed, case-insensitive name (§4).
