# Quickstart: Shared Households

How to check the feature works. Screen behavior is in `contracts/screens.md`, rules in `contracts/firestore.md`.

## Automated checks

```sh
./scripts/check.sh                      # format, analyze, all Flutter tests, spec coverage, rules tests
./scripts/test.sh test/data/household   # the Firestore repositories on fake_cloud_firestore
npm --prefix firestore-tests test       # the rules: an allow and a deny test per line of contracts/firestore.md
./scripts/spec-coverage.sh specs/002-shared-households
```

## By hand, on two phones

Needs two phones with test builds and two Google accounts (or one Google and one Apple account on iPhones). The rules must be deployed to the Firebase project (`scripts/deploy-firestore-rules.sh`), which the user does once deploys are back on.

1. **Start sharing** (story 1): on phone A, signed out, add a pet and log two events. Open the menu, tap "Share with others", sign in, tap "Start a household", keep the name, tap "Continue". The pet and both events are there, each "Logged by" you, and nothing is doubled (SC-004).
2. **Invite** (story 2): on A, Household → "Invite someone". On phone B, install, add a pet with the same name as A's and log an event. Tap "Share with others", sign in, "Join a household", and scan A's code. Choose "Bring the pets and events…" and answer "Same pet". B joins as a Member and sees A's events and its own on the same pet, and A's code reads "This code can't be used any more". Time it from install to seeing the pets: under 3 minutes (SC-001).
3. **Old codes** (story 2 scenario 3): scan the same code again from a third account: "This invite has already been used". Make a new code, wait 15 minutes, and scan it: "This invite has expired. Ask for a new one."
4. **Live and offline** (story 3): log on B; A shows it within 10 seconds (SC-002). Put B in airplane mode, log an event, turn the network back on: A shows it with the time it happened. Edit A's event on B: both show "Edited by <B's name>" with the time.
5. **Levels** (story 4): on B (a Member), Household shows no "Invite someone", "Rename" or member actions. On A, make B an admin: B now sees them. Hand ownership to B: B is the Owner and A an Admin.
6. **Leaving** (story 5): remove A from B's phone, or have A leave: A sees "You're no longer in <household>", and its events still show A's name on B.
7. **Sign out offline** (edge case): on B in airplane mode, log an event, then Account → "Sign out": the warning says 1 change would be lost.
8. **Delete account** (story 6): as the owner, "Delete account" names the owned household. Hand it over or delete it, then delete the account: the other phone shows "Former member" on its events.
