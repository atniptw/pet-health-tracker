#!/usr/bin/env bash
# Tests for how scripts/check.sh runs its steps and for its last line, on a copy
# of it in a scratch directory where every script, dart, flutter and npm it calls
# is a stub.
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
# Each stub records that it ran, and prints a line and exits 1 when its name is
# in $STUB_FAIL. The one named $STUB_BLOCK runs until it is stopped.
stub='#!/usr/bin/env bash
name=$(basename "$0")
echo "$name" >>"$STUB_LOG"
if [ "$name" = "${STUB_BLOCK:-}" ]; then exec sleep 60; fi
case " ${STUB_FAIL:-} " in *" $name "*) echo "$name says why"; exit 1 ;; esac'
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
# With no spec directories, only the spec checks have nothing to run on.
for name in $(cd "$dir/scripts" && ls | grep -v -e '^check\.sh$' -e '^spec-') dart flutter npm; do
  grep -qx "$name" "$dir/log" || fail "every step passing: expected $name to run"
done

run comment-check.sh
[ "$status" = 1 ] || fail "a failing step: expected exit 1, got $status"
[ "$last" = '==> check.sh failed in: comments' ] || fail "a failing step: expected '==> check.sh failed in: comments' last, got '$last'"
! grep -qx tests-changed.sh "$dir/log" || fail 'a failing step: expected the steps after it in its group not to run'
grep -qx npm "$dir/log" || fail 'a failing step: expected the other groups to run'
case "$output" in *'comment-check.sh says why'*) ;; *) fail "a failing step: expected its output, got: $output" ;; esac

run 'comment-check.sh coverage.sh'
[ "$status" = 1 ] || fail "steps failing in two groups: expected exit 1, got $status"
[ "$last" = '==> check.sh failed in: comments, coverage' ] || fail "steps failing in two groups: expected both named last, got '$last'"

run dart
[ "$last" = '==> check.sh failed in: format' ] || fail "failing format: expected '==> check.sh failed in: format' last, got '$last'"

run npm
[ "$last" = '==> check.sh failed in: firestore rules' ] || fail "failing rules tests: expected '==> check.sh failed in: firestore rules' last, got '$last'"

# A group that can't write its step, as on a full disk, still fails the run.
mkdir "$dir/full" "$dir/logs"
printf '#!/bin/sh\necho "%s"\n' "$dir/logs" >"$dir/full/mktemp"
chmod +x "$dir/full/mktemp"
ln -s /dev/null "$dir/logs/rules.step"
PATH="$dir/full:$PATH" run npm
[ "$status" = 1 ] || fail "a failing group with no step: expected exit 1, got $status"
[ "$last" = '==> check.sh failed in: rules' ] || fail "a failing group with no step: expected '==> check.sh failed in: rules' last, got '$last'"

# Ctrl-C reaches the whole process group. perl starts one, with SIGINT back to
# its default: check.sh runs this script in the background, where it is ignored.
: >"$dir/log"
STUB_BLOCK=npm STUB_LOG="$dir/log" PATH="$dir/bin:$PATH" \
  perl -e 'setpgrp; $SIG{INT} = "DEFAULT"; exec @ARGV' "$dir/scripts/check.sh" >"$dir/interrupted" 2>&1 &
pid=$!
for _ in $(seq 100); do grep -qx npm "$dir/log" && break; sleep 0.1; done
kill -INT -- "-$pid"
status=0
wait "$pid" || status=$?
last=$(tail -1 "$dir/interrupted")
[ "$status" = 130 ] || fail "Ctrl-C: expected exit 130, got $status"
[ "$last" = '==> check.sh interrupted' ] || fail "Ctrl-C: expected '==> check.sh interrupted' last, got '$last'"
for _ in $(seq 50); do kill -0 -- "-$pid" 2>/dev/null || break; sleep 0.1; done
if kill -0 -- "-$pid" 2>/dev/null; then
  fail 'Ctrl-C: expected the steps running to stop'
  kill -KILL -- "-$pid"
fi

[ "$failures" = 0 ] || exit 1
echo 'check.sh tests passed'
