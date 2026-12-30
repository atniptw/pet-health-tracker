# Contract: Screens

What this feature adds to spec 001's screens (`specs/001-medical-event-log/contracts/screens.md`), and what changes on them. Widget tests check these behaviors. Wording in quotes is the text shown. Actions a member's level doesn't allow are left out, not disabled (FR-010).

```text
Signed out: Log menu, First pet ──► "Share with others" ──► Sign in
                                                 ├─ "Start a household" ──► Your name ──► Log (household)
                                                 └─ "Join a household" ──► Your name ──► Scan ──► Join
Signed in:  Log, First pet app bar ──(household name)──► Households ──► switch, "Join a household" ──► Scan ──► Join
            Log menu ──► Household ──► Invite ──► Invite code
            │                     ├──► Member (level, hand over, remove)
            │                     └──► "Rename", "Leave", "Delete household"
            └──► Account ──► "Change name", "Sign out", "Delete account"
            First pet ──► Household, Account
            (pets or events on the phone) ──► Bring records ──► Log (household)
Signed in, no household yet:  Log menu, First pet ──► "Start a household" ──► Your name ──► Log (household)
                                                  ├─► "Join a household" ──► Your name ──► Scan ──► Join
                                                  └─► Account
```

## Sign in

- Opened from "Share with others" in the Log menu and on First pet while signed out.
- Explains that signing in lets the people they live with see and log for the same pets.
- "Continue with Google", and "Continue with Apple" on iOS only (FR-001). Closing the sign-in sheet stays on this screen.
- After a first sign-in: "Start a household" or "Join a household" (FR-002). After a later sign-in, the person's households open directly. If this phone has pets or events, Bring records opens first.
- No connection: "You need to be online to sign in". Any other failure is reported, and the buttons work again. Either way the person is left signed out.

## Bring records

- Shown when someone who already has an account signs in on a phone with pets or events on it (Clarifications 2026-11-29), or opens the app signed in with them still on the phone: after joining (research §6), when the app closed before a move began, or after an unfinished move was dropped (research §4).
- Asked once each time they sign in or open the app, over their household's Log. In no household, it isn't shown: the phone's log stays, and "Start a household" moves its records. Not asked about a household started or joined since, which sees to the records itself.
- Going back leads to Log for the household. The pets and events stay on the phone, show again after signing out, and Bring records opens again at the next start (user's decision, 2026-12-22).
- "Bring the pets and events on this phone into": the person's households, and "A new household of my own".
- Same-named pets in the household picked get the "Same pet" / "Different pet" question, as in Join. "Same pet" answers the phone pet's other questions with "Different pet". If they can't be read, the error is reported and "Your pets and events are still on this phone. Try again when you're online." shows with "Try again". An unfinished move into that household has its answers, so nothing is asked.
- "Bring them", enabled once a household is picked and each question answered, moves them as in Start a household, then opens Log for that household.

## Your name

- Shown at first sign-in: "Your name, as the others in your household see it", filled in from the account and editable, and "Continue", enabled for 1–40 characters; the field stops typing at 40 characters and 400 UTF-16 code units (research §7; user's decision while building T039, 2026-12-01) (FR-012). If the name can't be read, the error is reported and the field starts empty.
- "Continue" is disabled while saving. A failed save is reported without the name and leaves the screen open, with "Continue" working again.

## Start a household

- Creates the household, named "<name>'s household", with the person as Owner, and moves every pet and event on this phone into it (story 1 scenarios 1–2), then opens Log for it.
- While moving: "Moving your pets and events…". If it fails: "Your pets and events are still on this phone. Try again when you're online." and "Try again" (research §4). The same shows after 30 seconds without progress, and Log still opens if the move then finishes. "Try again" carries on with the same household and move (user's decisions, 2026-12-22). A failure is also reported, without the records' text.
- While the records are already moving into another household: "Your pets and events are already moving into <that household's name>." in place of the second move, which doesn't start, and no household is created for it. If that household's name can't be read, "Moving your pets and events…" shows instead. When the first move finishes, Log opens for its household. The message stays until the first move ends, without "Try again" after 30 seconds. If the first move fails, the message above shows with "Try again", which carries on with the first move, and from then on 30 seconds without progress offers "Try again" as usual. The same goes for Bring records and Join (research §4; what shows, which Log opens and what "Try again" does are the user's decisions, 2026-12-28 and 2026-12-29).
- Opens in place of Sign in and Your name, so going back leads to Log.
- "Start a household" in the Log menu and on First pet opens Your name first, as after a first sign-in. Until the household started has opened, starting one again carries on with that one, and if it has opened by the time "Continue" is tapped, the app goes back to its first screen (SC-004).
- At start-up and at sign-in, an unfinished move into one of the person's households shows the same messages in place of the app until it has finished, then the current household opens.
- At start-up and at sign-in, an unfinished move into a household the person isn't in is dropped, and Bring records opens if they are in another (research §4; user's decision, 2026-12-22).

## Scan

- Camera view with "Scan the code on the other person's phone". The camera permission is asked for the first time this opens. Refused: "Allow the camera in Settings to scan the code", until the person comes back to the app having allowed it.
- A camera that can't start for another reason: "The camera couldn't be started. Close this screen and try again." The failure is also reported (user's decision while building T024, 2026-12-29).
- A scanned code that isn't an invite: "That isn't an invite code".

## Join

- A valid code joins the household as a Member straight away (story 2 scenario 1). With no pets or events on this phone, Log opens for the household. Otherwise Join asks where they go, now that the household's pets can be read (research §6). If the phone's records can't be read, the error is reported and Log opens, as with none.
- It asks: "Bring the pets and events on this phone into <household name>" or "Keep them in a household of your own" (story 2 scenario 4).
- When bringing them, each of this phone's pets with the same name as a household pet, ignoring case, gets its own question: "Is your <name> the same pet as <household name>'s <name>?", with "Same pet" or "Different pet". "Continue" is enabled once each is answered (Clarifications 2026-11-29).
- "Continue" moves the records, as in Start a household, and opens Log for the household joined, also when the records went into a household of their own. If the app closes first, the records stay on the phone and Bring records opens at the next start.
- A code for a household the person is already in opens that household, as if they had just joined, and leaves the invite as it is (research §6; user's decision while building T022, 2026-12-28).
- A used, cancelled or expired code: "This invite has already been used", "This invite was cancelled" or "This invite has expired. Ask for a new one." (story 2 scenario 3). One that names no invite: "That isn't an invite code", as in Scan.
- Joining that fails for any other reason, such as being offline: "You need to be online to join" with "Try again", which uses the same scanned code. The failure is also reported, without the code (user's decision while building T023, 2026-12-28).

## Log (changes)

- Signed in: the app bar title is the current household's name, which opens Households (FR-018).
- Menu, signed out: adds "Share with others". Menu, signed in: adds "Household" and "Account".
- Signed in with no household yet, because they went back before it was created or creating it failed: the person keeps logging on the phone, the title stays "Log", and the menu adds "Start a household", "Join a household" and "Account" (user's decisions, 2026-12-22 and, for joining, while building T026, 2026-12-29).
- Pets, events and types are the current household's.
- If the person's household can't be read when the app opens, or the next one can't be opened once they stop being a member of the current one, the message is 001's: "Your pets couldn't be loaded. Close the app and open it again."
- When the person stops being a member of the current household: "You're no longer in <household name>", then the next household opens, or Households when there is none (edge cases).

## First pet (changes)

- In a household, the app bar title is its name, which opens Households as on Log, and "Add your first pet" is a heading above the form. Signed out or in no household, the title stays "Add your first pet" (FR-018; user's decision while building T026, 2026-12-29).
- Under the form, next to "See archived pets": the sharing items Log's menu adds, as text buttons. Signed out, "Share with others"; signed in, "Household" and "Account", or "Start a household", "Join a household" and "Account" with no household yet (user's decisions, 2026-12-22 and, for joining, 2026-12-29).

## Households

- The person's households by name, the current one marked. Tapping one makes it current and opens Log.
- "Join a household" (edge case: in one household already, join another) opens Scan, then Join in its place.
- With none left: "You're not in a household. Start one or join one.", with "Start a household" and "Join a household" (edge case: left the only household).

## Household

- The household name. "Rename" for admins and the owner (FR-003).
- Members (FR-011): each name with "Owner", "Admin" or "Member". Tapping a member opens Member for those allowed to act on them.
- "Invite someone" for admins and the owner (FR-004).
- "Leave household" for anyone but the owner, asking "Leave <household name>? You'll no longer see its pets and events." (story 5 scenario 1). For the owner: "Hand ownership to another member or delete the household first." (story 5 scenario 4).
- "Delete household" for the owner, asking "Delete <household name>? Its pets and events will be deleted for everyone." (FR-015).

## Invite code

- The QR code, large, with "Ask them to scan this with the app".
- "Cancel invite" (FR-004).
- Once the invite is used, cancelled or expired, the code is no longer shown: "This code can't be used any more" (FR-004: each code works once). Being cancelled counts once the server has it, since the code works until then.
- While the invite can't be made, offline or for any reason but the rules refusing it (Refused actions): "You need to be online to invite someone" with "Try again", in place of the code. The failure is also reported, without the invite (user's decision while building T023, 2026-12-28).
- A failed cancel is reported, and "Cancel invite" works again.

## Member

- The member's name and level.
- For the owner: "Make admin" or "Make member" (story 4 scenario 2); "Hand ownership to <name>", asking "Make <name> the owner? You'll become an admin." (story 4 scenario 3); "Remove from household".
- For an admin, on a Member: "Remove from household" (FR-013). Removing asks "Remove <name>? They'll no longer see this household's pets and events."

## Account

- "Change name" (FR-012).
- "Sign out". With unsent changes: "<n> changes haven't been sent yet and will be lost if you sign out now." with "Sign out anyway" and "Cancel" (Clarifications 2026-11-29). Signed out, the app shows this phone's own log (edge case), with any pets and events that weren't moved into a household.
- "Delete account", asking "Delete your account? You'll leave all your households. Events you logged stay, shown as by a former member." While the person owns a household: "You own <household names>. Hand each one to another member or delete it first." (story 6 scenario 2). Asks them to sign in again before deleting (research §13).

## Pet history and Event (changes)

- Each event tile adds "Logged by <name>" and, once edited, "Edited by <name>, <date and time>", or "Edited by <name>" alone while the edit hasn't reached the server (FR-006, SC-005; data-model.md, user's decision while building T014, 2026-12-11). A name that is no longer there reads "Former member" (FR-016).
- The summary and the gaps use every member's events (FR-008).
- Signed out, tiles show no "Logged by".

## Refused actions

- A household action the rules refuse (renaming, levels, handing over, invites, removing, leaving, deleting, which wait for the server): "You can't do that in this household" (FR-010, research §11).
