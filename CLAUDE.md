# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Goal

A mobile app (iOS + Android) for pet owners to record their pets' medical events so they can tell a vet what happened, when and how often. It is a medical record, not a diary or a social feed. The first priority is **fast logging**: capturing what happened and when, with as little friction as possible. The audience is pet owners in general, not just a single household.

## Rules and workflow

The project is a [Spec Kit](https://github.com/github/spec-kit) project. Its rules and workflow are in the constitution, `.specify/memory/constitution.md`, which takes precedence over this file and is imported here in full, so every session and reviewer agent has it in context. The `/speckit-*` skills write each feature's `spec.md`, `plan.md` and `tasks.md` under `specs/`.

@.specify/memory/constitution.md

Each commit is staged exactly, reviewed with the `targeted-review` skill, and made with `git commit -q -m "<type>: <subject>"`. The commit gate (`.claude/hooks/review-gate.sh`) denies it until every reviewer `./scripts/required-reviewers.sh` names has passed the staged diff, and allows only `-m`, `-q`, `-s`, `-v`, `--amend`, `--no-edit`, `--allow-empty` and `--dry-run`. `git commit --dry-run -q -m x` names the reviewers still missing. Don't stage while reviewers run. The pre-push hook runs `check.sh` on every push, and CI runs it again with `scripts/tests-changed.sh` and the integration tests on every pull request, and on every push to `main` before anything deploys. `docs/dev-workflow/plan.md` has the details.

## Implementing a task

Each task in a feature's `tasks.md` is one commit. For a task in `specs/<feature>/`:

1. **Read** the task, and the spec sentences behind each id on its **Covers** line.
2. **Test first**: write the tests, putting each covered id in a test's name, for example `testWidgets('001-US1-S3: several pets, none logged for → no pet picked', …)`. Use the wording in the feature's `contracts/screens.md` and the helpers in `test/support/`. Run `./scripts/test.sh <test files>` and see each new test fail for the reason the spec gives. When the fix is already written, `./scripts/fails-without-fix.sh <test files>` runs them against `HEAD`'s `lib/` in a temporary worktree instead, without stashing or changing this checkout.
3. **Build** until `./scripts/test.sh <test files>` passes, then run `./scripts/check.sh` and, before the review, `dart tool/untested_guards.dart <test files>`. It lists the changes to the task's conditions in `lib/` that no test notices, such as one being always true: add the missing test, or drop the condition if it isn't needed. `docs/dev-workflow/plan.md` says which conditions it tries.
4. **Done** when `./scripts/spec-coverage.sh specs/<feature>` lists each id on the task's Covers line as covered, `check.sh` passes, and the `targeted-review` skill passes on the staged task. Before staging, search `specs/` and `docs/` with `git grep` for the behavior, names and messages the task changes, and correct each line it makes untrue. If the task changes code that a `decisions.md` entry names, update that entry's Changed and To undo lines to match. Tick the task in `tasks.md` and add its row to the feature's `build-log.md` before staging, since the commit gate accepts only the diff that was reviewed. Then commit with `git commit -q -m "<type>: <subject>"`.
5. **Merge** after the last task of each phase: push the branch and open a pull request with `gh`. CI runs `check.sh` and the integration tests on it; rebase-merge it to `main` once they pass (`gh pr checks <number> --watch`), where CI runs them again.

Stop rules:

1. The same check failing after three different fixes: stop and tell the user what was tried, rather than trying a fourth.
2. Never change a test's expectation, skip a test or loosen a check to get a task through. If a test looks wrong, quote the spec sentence that shows it, or ask.
3. A spec gap or a conflict between spec, plan and contracts: stop and ask (`/speckit-clarify`), rather than guessing.
4. Change only the files the task needs. Something else that's broken becomes a new task in `tasks.md`, not part of this one.
5. A reviewer `FAIL` that still stands after one round of fixes, or that conflicts with the spec: ask the user.
6. Start a fresh session for each phase in `tasks.md`; the ticked tasks carry the state. When the phase before it has merged, the session first runs the `harness-review` skill (constitution, workflow step 6) and waits for the user's decisions on its proposals.

The choices Claude made in the earlier autonomous runs, where it would otherwise have asked, are in each feature's `decisions.md`, waiting for the user's review (`docs/dev-workflow/autonomous-runs.md`).

## Project state

Flutter app (package `pet_health_tracker`, org `com.pootzandboogie` (Pootz&Boogie, the author's hobby-project label), iOS + Android only), in its rebuild period (constitution, principle III). The app is the medical event log from spec 001 (`lib/app.dart`). Signed out, its records are stored on the phone in SQLite. Someone who signs in can start a household, or bring them into one they are in, which moves them to Firestore (`lib/ui/session/session.dart` picks which records show). Tapping the household's name opens their households, to switch between them or join another by scanning an invite code. An admin or the owner shows that code on Household ("Invite someone"), and someone new to the app can join with it after signing in. The Firestore rules allow what `specs/002-shared-households/contracts/firestore.md` sets out and deny everything else; while deploys are off, the live project's rules may be older. The app before the rebuild is tagged `pre-rebuild`. Crashlytics reports crashes from release builds.

## CI

`.github/workflows/release.yml` runs `scripts/check.sh` and the integration tests on an Android emulator on every pull request and every push to `main`. After a push to `main` it then deploys Firestore rules and uploads to the Play internal testing track (fastlane, `android/fastlane/`). Deploy jobs are gated by repo variables (`FIRESTORE_RULES_DEPLOY_ENABLED`, `ANDROID_DEPLOY_ENABLED`, `IOS_DEPLOY_ENABLED`). Android deploys roll out straight to internal testers and iOS deploys upload to TestFlight (`ios/fastlane/`). All three variables are `false` for the rebuild period, so pushes to `main` run the checks and integration tests but deploy nothing. There is no production release yet: builds go only to Play internal testing and TestFlight. Setup steps and secrets are in `docs/ci.md`.

## Specs and design docs

The rebuild is specified in `specs/001-medical-event-log`, `specs/002-shared-households` and `specs/003-vet-view`. 001 has its plan, data model and tasks, and is implemented: adding pets, logging events, seeing a pet's history, editing and deleting events, and archiving and restoring pets work. 002 has its plan, research, data model, contracts and tasks, and is partly built: its tasks show which are done. 003 is a spec only. Each feature's plan, data model and tasks go in its `specs/NNN-name/` directory, with its tasks showing which are done. The Firebase project, its cost limits and the sign-in providers' setup are in `docs/firebase-setup.md`. Reviewer agents (`.claude/agents/`) and the commit gates are described in `docs/dev-workflow/plan.md`, and the `decisions.md` left by the earlier autonomous runs in `docs/dev-workflow/autonomous-runs.md`. Keep them updated when decisions change or a planned piece ships.

## Commands

```
git config core.hooksPath .githooks      # once per clone: run checks before every push
flutter pub get                          # install dependencies
flutter run                              # run on a connected device/emulator
./scripts/check.sh                       # everything CI checks: format, analyze, tests (through scripts/test.sh), fails-without-fix and untested-guards tests, spec coverage, spec status, size limits, comment phrases, tests changed with lib/, coverage, hook tests, reviewer-mapping tests, review-gate tests, git hook tests, rules tests; runs them in groups at the same time; its last line says it passed or names the steps that failed
./scripts/test.sh                        # run all tests in test/, in the America/Chicago time zone, printing only failures; use it instead of flutter test for test/
./scripts/test.sh test/app_test.dart     # run a single test file
./scripts/test.sh --plain-name "<test name>"  # run a single test by name
./scripts/fails-without-fix.sh <test files>  # see the tests fail with HEAD's lib/ and the working tree's test/
dart tool/untested_guards.dart <test files>  # ways to remove or fix a condition changed in lib/ since HEAD that the tests still pass with; takes a minute or two on a large task, so run it in the background
./scripts/spec-coverage.sh [--strict] <spec dir>…  # spec ids (NNN-US<n>-S<m>, NNN-FR-NNN, NNN-EC-NN, NNN-SC-NNN) that no test name (in test/, integration_test/ or firestore-tests/*.test.js) or untested.md line covers; fails on unknown ids, and with --strict on missing ones
./scripts/spec-status.sh <spec dir>     # spec.md's Status says Implemented exactly when every task in tasks.md is ticked
npm --prefix firestore-tests test        # security rules tests (starts the Firestore emulator on 8180)
dart tool/size_check.dart                # size limits for lib/ (300 lines a file, 40 a function) against tool/size_baseline.txt
./scripts/comment-check.sh               # comments with wording like "for now" or "v2" (allowed uses in scripts/comment-allowlist.txt)
./scripts/tests-changed.sh [<from> <to>]  # commits that change lib/ without tests, unless a refactor (default: not yet on origin/main)
./scripts/required-reviewers.sh [<from> <to>]  # reviewer agents a diff needs (default: the staged change); --hashes for the commit gate
./scripts/test-<name>.sh                 # tests for scripts/<name>.sh (test-test-sh.sh for test.sh, test-check-sh.sh for check.sh); test-hooks.sh and test-review-gate.sh test .claude/hooks, test-githooks.sh tests .githooks
specify check                            # Spec Kit CLI, installed with uv tool install specify-cli --from git+https://github.com/github/spec-kit.git; its skills are /speckit-*
flutter test integration_test            # smoke test on a running device
```

`pubspec.lock`, `Gemfile.lock` (fastlane), and `firestore-tests/package-lock.json` are committed. Other `*.lock` files are git-ignored.
