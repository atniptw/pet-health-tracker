#!/usr/bin/env bash
# Tests for scripts/check.sh's last line, run on a copy of it in a scratch
# directory where every script, dart, flutter and npm it calls is a stub.
set -euo pipefail
cd "$(dirname "$0")/.."
script="$PWD/scripts/check.sh"

failures=0
fail() {
  echo "FAIL check.sh: $1"
  failures=$((failures + 1))
}

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
mkdir -p "$dir/scripts" "$dir/bin" "$dir/lib" "$dir/test" "$dir/integration_test" "$dir/tool" "$dir/specs" "$dir/firestore-tests/node_modules"
touch "$dir/lib/app.dart"
cp "$script" "$dir/scripts/check.sh"
# Each stub records that it ran, and exits 1 when its name is $STUB_FAIL.
stub='#!/usr/bin/env bash
name=$(basename "$0")
echo "$name" >>"$STUB_LOG"
[ "$name" != "${STUB_FAIL:-}" ]'
for name in $(grep -oE '\./scripts/[a-z-]+\.sh' "$script" | sort -u | sed 's|\./scripts/||'); do
  [ "$name" = check.sh ] && continue
  printf '%s\n' "$stub" >"$dir/scripts/$name"
done
for name in dart flutter npm; do printf '%s\n' "$stub" >"$dir/bin/$name"; done
chmod +x "$dir"/scripts/*.sh "$dir"/bin/*

# Runs the copy with $1 failing; sets $status, $output and $last.
run() {
  status=0
  : >"$dir/log"
  output=$(STUB_FAIL=$1 STUB_LOG="$dir/log" PATH="$dir/bin:$PATH" "$dir/scripts/check.sh" 2>&1) || status=$?
  last=$(printf '%s\n' "$output" | tail -1)
}

run ''
[ "$status" = 0 ] || fail "every step passing: expected exit 0, got $status"
[ "$last" = '==> check.sh passed' ] || fail "every step passing: expected '==> check.sh passed' last, got '$last'"
grep -qx npm "$dir/log" || fail 'every step passing: expected the rules tests to run'

run comment-check.sh
[ "$status" = 1 ] || fail "a failing step: expected exit 1, got $status"
[ "$last" = '==> check.sh failed in: comments' ] || fail "a failing step: expected '==> check.sh failed in: comments' last, got '$last'"
! grep -qx tests-changed.sh "$dir/log" || fail 'a failing step: expected the steps after it not to run'

run dart
[ "$last" = '==> check.sh failed in: format' ] || fail "failing format: expected '==> check.sh failed in: format' last, got '$last'"

run npm
[ "$last" = '==> check.sh failed in: firestore rules' ] || fail "failing rules tests: expected '==> check.sh failed in: firestore rules' last, got '$last'"

[ "$failures" = 0 ] || exit 1
echo 'check.sh tests passed'
