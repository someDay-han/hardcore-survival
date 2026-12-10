#!/usr/bin/env bash
# Ticket 02 acceptance checks. Exercises only the public command interface:
#   AC1 - tools/run_tests.sh runs the suite green and exits 0
#   AC2 - a deliberately failing test makes tools/run_tests.sh exit non-zero
#   AC3 - the command works with no display, no network and no Android SDK
#   AC4 - ticket 01's tools/verify_skeleton.sh still works
# Any FAIL makes this script exit non-zero. No failure is faked or ignored.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUN="$ROOT/tools/run_tests.sh"
FAIL_TEST="$ROOT/test/test_deliberate_failure.gd"
TMP="$(mktemp -d)"
trap 'if [ -d "$TMP/test_saved" ]; then mv "$TMP/test_saved" "$ROOT/test"; fi; rm -rf "$TMP"; rm -f "$FAIL_TEST"' EXIT

failures=0
pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1" >&2; failures=$((failures + 1)); }

if [ ! -f "$RUN" ]; then
	echo "FATAL: $RUN is missing" >&2
	exit 2
fi

# --- AC1: green suite -------------------------------------------------------
"$RUN" >"$TMP/green.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'All tests passed' "$TMP/green.log"; then
	pass "test suite runs green and exits 0"
else
	fail "green suite did not exit 0 (rc=$rc): $(tail -n 4 "$TMP/green.log" | tr '\n' ' ')"
fi

# --- AC1b: an empty suite must never be reported green ----------------------
# GUT itself exits 0 when it discovers no tests, so the runner must reject it.
mv "$ROOT/test" "$TMP/test_saved"
"$RUN" >"$TMP/empty.log" 2>&1
rc=$?
mv "$TMP/test_saved" "$ROOT/test"
if [ "$rc" -ne 0 ] && grep -q 'no tests' "$TMP/empty.log"; then
	pass "empty suite exits non-zero (no fake green)"
else
	fail "empty suite reported success (rc=$rc): $(tail -n 4 "$TMP/empty.log" | tr '\n' ' ')"
fi

# --- AC2: a real failing test must produce a non-zero exit ------------------
cat >"$FAIL_TEST" <<'EOF'
extends GutTest

func test_deliberate_failure() -> void:
	assert_eq(1, 2, "intentional failure to prove fail-loud exit")
EOF
"$RUN" >"$TMP/fail.log" 2>&1
rc=$?
if [ "$rc" -ne 0 ] && grep -q '1 failing tests' "$TMP/fail.log"; then
	pass "deliberately failing test exits non-zero (rc=$rc)"
else
	fail "failing test did not fail loudly (rc=$rc): $(tail -n 4 "$TMP/fail.log" | tr '\n' ' ')"
fi
rm -f "$FAIL_TEST"

# --- AC3: no graphics window, emulator or network needed --------------------
# No DISPLAY/WAYLAND_DISPLAY and every HTTP proxy points at a closed port,
# so any attempt to draw a window or reach the network would fail the run.
env -u DISPLAY -u WAYLAND_DISPLAY \
	http_proxy=http://127.0.0.1:9 https_proxy=http://127.0.0.1:9 \
	HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 \
	"$RUN" >"$TMP/offline.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'All tests passed' "$TMP/offline.log"; then
	pass "suite is green without display, network proxies or Android emulator"
else
	fail "suite needs display/network/emulator (rc=$rc): $(tail -n 4 "$TMP/offline.log" | tr '\n' ' ')"
fi

# --- AC4: ticket 01 regression --------------------------------------------
"$ROOT/tools/verify_skeleton.sh" >"$TMP/skeleton.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && ! grep -q '^FAIL' "$TMP/skeleton.log"; then
	pass "ticket 01 verify_skeleton.sh still passes"
else
	fail "ticket 01 verify_skeleton.sh regressed (rc=$rc): $(tail -n 4 "$TMP/skeleton.log" | tr '\n' ' ')"
fi

printf '\nsummary: failures=%d\n' "$failures"
exit "$failures"
