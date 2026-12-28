#!/usr/bin/env bash
# Tests for tool/untested_guards.dart as a whole, run in a scratch repository
# with a stand-in for flutter that reads the lib/ files it was run with.
# test/tool/untested_guards_test.dart tests its parts.
set -euo pipefail
cd "$(dirname "$0")/.."
tool="$PWD/tool/untested_guards.dart"
# check.sh runs from the pre-push hook, where git exports these. Left set, they
# would point the scratch repo's git commands at the real repository.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_COMMON_DIR GIT_PREFIX

failures=0
fail() {
  echo "FAIL untested_guards.dart: $1"
  failures=$((failures + 1))
}

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
repo="$dir/repo"
mkdir -p "$repo/lib" "$repo/test" "$dir/tmp"
printf 'void f() {\n  if (before) g();\n}\n' >"$repo/lib/a.dart"
echo 'final y = 1;' >"$repo/lib/c.dart"
echo 'void main() {}' | tee "$repo/test/a_test.dart" >"$repo/test/other_test.dart"
git -C "$repo" init -q -b main
# A setting of the person running it that changes the paths in a diff.
git -C "$repo" config diff.noprefix true
git -C "$repo" add .
git -C "$repo" -c user.name=t -c user.email=t@t commit -q -m init
printf 'void f() {\n  if (before) g();\n  if (tested) g();\n  if (shared) g();\n  if (hangs) g();\n  if (untested) g();\n}\n' >"$repo/lib/a.dart"
git -C "$repo" add lib/a.dart
printf 'final x = [if (created) 1];\n' >"$repo/lib/b.dart"

echo 'final y = unstaged ? 1 : 2;' >"$repo/lib/c.dart"

# In the stand-in, every test needs the condition "tested", only other_test.dart
# needs "shared", and tests hang without "hangs". All fail when BROKEN is set.
cat >"$dir/flutter" <<'FLUTTER'
#!/usr/bin/env bash
echo "$*" >>"$(dirname "$0")/runs"
echo 'the stand-in ran'
[ -z "${BROKEN:-}" ] || exit 1
grep -q 'if (tested)' lib/a.dart || exit 1
# The last scenario has only "tested".
[ "$(wc -l <lib/a.dart)" -gt 4 ] || exit 0
grep -q 'if (hangs)' lib/a.dart || exec sleep 60
case "$*" in *test/other_test.dart*) grep -q 'if (shared)' lib/a.dart ;; esac
FLUTTER
chmod +x "$dir/flutter"

# Runs the tool with the given test files; sets $status and $output.
run() {
  status=0
  output=$(cd "$repo" && TMPDIR="$dir/tmp" FLUTTER="$dir/flutter" UNTESTED_GUARDS_LIMIT=3 dart "$tool" "$@" 2>&1) || status=$?
}
checkout() { (cd "$repo" && git status --short && cat lib/*.dart); }

before=$(checkout)
SECONDS=0
run test/a_test.dart test/other_test.dart
[ "$SECONDS" -lt 45 ] || fail "a run that hangs: expected it to be stopped, took ${SECONDS}s"
[ "$status" = 1 ] || fail "an untested condition: expected exit 1, got $status: $output"
expected='lib/a.dart:6: no test fails when `untested` is always false
lib/a.dart:6: no test fails when `untested` is always true
lib/b.dart:1: no test fails when `created` is always false
lib/b.dart:1: no test fails when `created` is always true
lib/c.dart:1: no test fails when `unstaged` is always false
lib/c.dart:1: no test fails when `unstaged` is always true
6 of 12 removals untested'
[ "$(printf '%s\n' "$output" | sort)" = "$(printf '%s\n' "$expected" | sort)" ] ||
  fail "an untested condition: expected each new one that no test needs, got: $output"
grep -q 'test/a_test.dart$' "$dir/runs" || fail "expected the given tests to run, got: $(cat "$dir/runs")"
[ "$(checkout)" = "$before" ] || fail 'it changed the checkout'
[ -z "$(ls "$dir/tmp")" ] || fail "it left its copies behind: $(ls "$dir/tmp")"

export BROKEN=1
run test/a_test.dart
unset BROKEN
[ "$status" = 2 ] || fail "tests that fail to begin with: expected exit 2, got $status: $output"
case "$output" in *'the stand-in ran'*'fail before anything is removed'*) ;; *) fail "tests that fail to begin with: expected their output and the reason, got: $output" ;; esac
[ -z "$(ls "$dir/tmp")" ] || fail 'it left its copies behind after a failure'

run
[ "$status" = 2 ] || fail "no test files: expected exit 2, got $status"

printf 'void f() {\n  if (before) g();\n  if (tested) g();\n}\n' >"$repo/lib/a.dart"
rm "$repo/lib/b.dart"
git -C "$repo" checkout -q lib/c.dart
run test/a_test.dart
[ "$status" = 0 ] || fail "every condition tested: expected exit 0, got $status: $output"
[ "$output" = '0 of 2 removals untested' ] || fail "every condition tested: expected 0 of 2, got: $output"

if [ "$failures" -gt 0 ]; then
  echo "$failures untested-guards test(s) failed"
  exit 1
fi
echo 'untested-guards tests passed'
