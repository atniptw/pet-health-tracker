# Tasks: Development workflow: reviewers and gates

**Spec**: [spec.md](spec.md) | **Plan**: [plan.md](plan.md)

One commit per task, each safe to ship on its own.

- [x] T001 Hook: block `--no-verify`
- [x] T002 Coverage ratchet
- [x] T003 Agent definitions
- [x] T004 Rewrite `targeted-review` to use the named agents
- [x] T005 Mechanical checks: size limits with a baseline, banned comment phrases, tests present
- [x] T006 Review gate and stamp hooks
- T007 Push reminder hook: dropped, see *Push reminder* under Hooks in [plan.md](plan.md).
- [x] T008 Workflow section in `CLAUDE.md`
- [x] T009 Harness review after each phase: the `harness-review` skill and constitution workflow step 6
- [x] T010 Reviewer Bash denials say what to send instead: one command per call, no `git -C`, `git grep -e` per alternative, the Grep or Read tool (harness review of 001 Phase 6)
- [x] T011 The commit gate's denial says when nothing chained with the commit ran, and `targeted-review` checks the fixes are staged before reviewers re-check them (harness review of 001 Phase 6)
- [x] T012 Reviewers search with `git grep` and `git ls-files`: the hook's denials and `review-protocol` stop sending them to a Grep or Glob tool Claude Code doesn't give them, and say to put `.` in a `git grep` pattern in place of a character the hook refuses (harness review of 001 Phase 7)
- [x] T013 `check.sh` checks each spec's Status line against its `tasks.md` (`scripts/spec-status.sh`): `Implemented` once every task is ticked, and not while one is open (harness review of 001 Phase 8)
- [x] T014 `CLAUDE.md` *Implementing a task* says to update a `decisions.md` entry's Changed and To undo lines when a task changes the code it names (harness review of 001 Phase 8)
- [x] T015 `review-protocol` tells reviewers not to report what they predict formatting, `flutter analyze` or the tests will say, since `check.sh` runs them, and release-safety's *Standalone commit* item leaves that to `check.sh` (harness review of 001 Phase 8)
- [x] T016 A SessionStart hook (`.claude/hooks/merged-branch.sh`) says when the checked-out branch's pull request has already merged, and how to get onto `main` (harness review of 001 Phase 9)
- [x] T017 `scripts/fails-without-fix.sh` runs the given tests against `HEAD`'s `lib/` in a temporary worktree, so a test can be seen failing without its fix without stashing, and `CLAUDE.md` step 2 points to it (harness review of 001 Phase 9)
- [x] T018 `scripts/spec-coverage.sh` also finds spec ids in the test names in `firestore-tests/*.test.js`, so ids that only the rules tests check, such as spec 002's 002-SC-003, count as covered; tested in `scripts/test-spec-coverage.sh`, with `CLAUDE.md` *Commands* and `docs/ci.md` updated (user's decision while writing spec 002's tasks, 2026-11-29)
- [x] T019 `scripts/check.sh` ends with `==> check.sh passed`, or `==> check.sh failed in: <step>`, so the tail of its output gives the result; tested in `scripts/test-check-sh.sh` (harness review of 002 Phase 1)
- [x] T020 The commit gate drops the body of a heredoc fed to `python`, `perl`, `node` or `ruby` before looking for a commit, so a script that only mentions `git commit` isn't denied; a heredoc fed to anything else, or on a line with a `(`, a backtick, a `|` or a `>`, is still read; tested in `scripts/test-review-gate.sh` (harness review of 002 Phase 1)
- [x] T021 `scripts/coverage.sh` lists the uncovered lines when coverage is below the minimum, so a gap that only shows on CI can be found from its log; tested in `scripts/test-coverage.sh` (user's decision, 2026-12-22, after CI on `main` failed at 99.94% following 002 Phase 2)
- [x] T022 `.github/workflows/release.yml` also runs the **test** and **smoke-android** jobs on pull requests to `main`, with the deploy jobs only on a push, and `CLAUDE.md` step 5 merges a pull request once they pass (harness review of 002 Phase 2)
- [x] T023 `firebase-tools` in `firestore-tests/` goes from 15.32.1 to 16.0.1, which takes the patched `tar` 8 that 15.x holds back, so Dependabot's `tar` updates stop failing; its emulators need Java 25, so the **test** and **smoke-android** jobs install that (harness review of 002 Phase 2)
- [x] T024 `scripts/check.sh` runs its steps in groups at the same time, and its last line names every step that failed; `scripts/test-review-gate.sh` runs the gate checks that change nothing four at a time. The same checks take about 70 seconds rather than 110, so there is no reason to run a copy of it instead (harness review of 002 Phase 3)
- [x] T025 `dart tool/untested_guards.dart <test files>` lists the ways to remove or fix a condition changed in `lib/` that its tests still pass with, and `CLAUDE.md` step 3 runs it before the review; tested in `scripts/test-untested-guards.sh` and `test/tool/untested_guards_test.dart` (harness review of 002 Phase 3)
- [x] T026 `CLAUDE.md` *Implementing a task* says to search `specs/` and `docs/` for what a task changes before staging it, and to correct the lines it makes untrue, since docs-sync failed every task of the phase on them (harness review of 002 Phase 3)
