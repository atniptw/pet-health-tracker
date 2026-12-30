# Build log: Shared Households

The rebuild is a test of how far the specs alone get (constitution III). Each task adds its row here in its own commit, so the record is there to compare against `pre-rebuild` at the end.

- **Review rounds**: how many times `targeted-review` ran before every reviewer passed.
- **Reviewer FAILs**: each reviewer that failed, with its count of findings, for example `test-quality 2, clean-code 1`.
- **Clarify questions**: questions asked through `/speckit-clarify` or put to the user because the spec, plan or contracts had a gap or a conflict.
- **Stop rules**: the stop rules in `CLAUDE.md` (*Implementing a task*) that were hit, by number.
- **User stepped in**: the user corrected, redirected or decided something during the task, in a few words.
- **Decisions**: the `decisions.md` entries the task added in the autonomous runs (`docs/dev-workflow/autonomous-runs.md`), for example `D-003, D-004`.

| Task | Review rounds | Reviewer FAILs | Clarify questions | Stop rules | User stepped in | Decisions |
|---|---|---|---|---|---|---|
| T001 | 1 | — | 1 | 3 | chose to raise `firebase_core` and `firebase_crashlytics` with the new packages | — |
| T002 | 2 | test-quality 1 | — | — | — | — |
| T003 | 2 | clean-code 1, test-quality 2 | — | — | — | — |
| T004 | 3 | docs-sync 1, security 1, test-quality 1 | 2 | 3 | chose SHA-256 ids, and a 400 code-unit name cap as new task T039 | — |
| T005 | 1 | — | — | — | — | — |
| T039 | 3 | flutter-lifecycle 1, docs-sync 2, comment-hygiene 1, scope-guard 1 | 3 | 4, 5 | chose to cap the fields in T039 and the Your name field (T018), and new task T040 for the household name | — |
| T006 | 2 | comment-hygiene 1, docs-sync 3, test-quality 1 | — | — | — | — |
| T007 | 2 | test-quality 2 | — | — | — | — |
| T008 | 3 | comment-hygiene 1, security 1, test-quality 4 | 2 | 3, 5 | chose to expire invites 15 minutes after `createdAt`, with no stored `expiresAt`, and to limit memberships' fields with `joinedAt` the server's time | — |
| T009 | 2 | comment-hygiene 1, test-quality 2 | — | — | — | — |
| T010 | 1 | — | — | — | — | — |
| T011 | 1 | — | — | — | — | — |
| T012 | 2 | clean-code 1, docs-sync 2 | 1 | 3 | chose that pet, event type and event writes return once queued, without waiting for the server, and household actions wait | — |
| T013 | 2 | clean-code 1, comment-hygiene 1 | — | — | — | — |
| T014 | 3 | docs-sync 1, flutter-lifecycle 1, security 1, test-quality 2 | 1 | 3 | chose that `editedAt` is the server's time | — |
| T015 | 2 | clean-code 1, comment-hygiene 3, flutter-lifecycle 1, security 1, test-quality 1 | 1 | 3 | chose that a first sign-in creates `people/{uid}` with the account's name, cut to 40 characters and 400 UTF-16 code units, or "Me" | — |
| T040 | 1 | — | — | — | — | — |
| T016 | 2 | docs-sync 2, security 1, test-quality 4 | 2 | 3 | chose to save the "same pet" answers on the phone (`moving_same_pets`), and that a resumed move skips the pets and events that have arrived | — |
| T017 | 3 | comment-hygiene 2, docs-sync 1, flutter-lifecycle 2, test-quality 4 | — | — | — | — |
| T018 | 2 | clean-code 1, docs-sync 1, flutter-lifecycle 1, security 1, test-quality 3 | — | — | — | — |
| T019 | 2 | comment-hygiene 1, docs-sync 1, flutter-lifecycle 1, test-quality 7 | — | — | chose what happens when a move doesn't finish: "Try again" keeps to the same household, 30 seconds without progress offers it, and a move into a household the person isn't in is dropped | — |
| T020 | 2 | docs-sync 3, flutter-lifecycle 1, test-quality 4 | 2 | 3 | chose that "Share with others" is also on "Add your first pet", and that someone signed in with no household yet keeps logging on the phone, with "Start a household" and "Account" in the menu | — |
| T021 | 3 | clean-code 2, comment-hygiene 3, docs-sync 5, release-safety 1, test-quality 6 | 1 | 3 | chose that going back from Bring records opens Log, leaves the records on the phone and asks again at the next start | — |
| T022 | 3 | clean-code 2, comment-hygiene 3, docs-sync 2, test-quality 4 | 1 | 3 | chose that scanning a code for a household they're already in opens it | — |
| T023 | 2 | clean-code 1, docs-sync 1 | 1 | 3 | chose what shows when an invite can't be made and when joining fails: "You need to be online to …" with "Try again" | — |
| T024 | 2 | docs-sync 1, flutter-lifecycle 1 | 1 | 3 | chose what Scan says when the camera can't start | — |
| T041 | 2 | clean-code 1, docs-sync 2 | 2 | 3 | chose what shows when a second move is held back: where the records are already going, then that household's Log; and that "Try again" finishes the first move if it fails | — |
| T025 | 2 | comment-hygiene 1 | — | — | — | — |
| T026 | 2 | docs-sync 1 | 2 | 3 | chose that a household with no pets shows its name as the title, opening Households, and that someone signed in with no household can also join one from Log's menu and "Add your first pet" | — |
| T027 | 2 | comment-hygiene 1, test-quality 1 | — | — | — | — |
