#!/usr/bin/env bash
# Ticket 05 acceptance checks. Exercises external behavior only:
#   AC1 - shipped config yields an 8-minute day of 16 x 30s segments
#   AC2 - phases advance day -> dusk -> night -> day across assertable boundaries
#   AC3 - crossing a boundary emits ordered events; none inside a phase
#   AC4 - RED->GREEN: config-only edits change cadence and boundaries, restoring
#         config changes them back (no logic edit involved)
#   AC5 - all cadence numbers live in config, not in the core source
#   AC6 - the headless GUT suite is green
# Any FAIL makes this script exit non-zero. Nothing is faked or ignored.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
CONFIG="$ROOT/config/simulation.json"
CORE="$ROOT/simulation/simulation_core.gd"
PROBE="res://tools/probe_phase_engine.gd"
BACKUP="$(mktemp)"
TMP="$(mktemp -d)"
trap 'cp "$BACKUP" "$CONFIG" 2>/dev/null; rm -rf "$TMP" "$BACKUP"' EXIT
cp "$CONFIG" "$BACKUP"

failures=0
pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1" >&2; failures=$((failures + 1)); }

if [ ! -x "$GODOT" ]; then
	echo "FATAL: Godot binary not executable: $GODOT" >&2
	exit 2
fi

probe() {
	"$GODOT" --headless --path "$ROOT" --script "$PROBE" 2>&1 | grep '^PHASE_'
}

get() {
	probe | grep "^$1:" | head -n 1
}

EXPECTED_SEQ='day,day,day,day,day,day,day,dusk,dusk,dusk,dusk,night,night,night,night,day'
EXPECTED_ORDER='day->dusk,dusk->night,night->day'

# --- AC1: eight-minute day in sixteen thirty-second segments ---------------
day_seconds="$(get PHASE_DAY_SECONDS)"
if [ "$day_seconds" = "PHASE_DAY_SECONDS:480.000" ]; then
	pass "shipped config yields a 480s (8 minute) day"
else
	fail "shipped day length wrong: '$day_seconds'"
fi

# --- AC2/A3: order, boundaries and emitted events --------------------------
sequence="$(get PHASE_SEQUENCE)"
if [ "$sequence" = "PHASE_SEQUENCE:$EXPECTED_SEQ" ]; then
	pass "phase order is day -> dusk -> night -> day across 16 segments"
else
	fail "phase sequence wrong: '$sequence'"
fi

count="$(get PHASE_EVENT_COUNT)"
if [ "$count" = "PHASE_EVENT_COUNT:3" ]; then
	pass "exactly one event per boundary crossing (3 per day)"
else
	fail "boundary event count wrong: '$count'"
fi

order="$(get PHASE_EVENT_ORDER)"
if [ "$order" = "PHASE_EVENT_ORDER:$EXPECTED_ORDER" ]; then
	pass "boundary events are emitted in temporal order"
else
	fail "boundary event order wrong: '$order'"
fi

# --- AC4: RED -> GREEN by editing config only ------------------------------
# RED 1: change the segment duration; the observed day length must change.
sed -i 's/"seconds_per_segment": 30.0/"seconds_per_segment": 60.0/' "$CONFIG"
red_seconds="$(get PHASE_DAY_SECONDS)"
if [ "$red_seconds" = "PHASE_DAY_SECONDS:960.000" ]; then
	pass "RED: config-only cadence change moves the day length to 960s"
else
	fail "config cadence change had no effect: '$red_seconds'"
fi

# RED 2: change the phase proportion; the observed boundaries must move.
cp "$BACKUP" "$CONFIG"
sed -i 's/"name": "day", "segments": 8/"name": "day", "segments": 10/' "$CONFIG"
sed -i 's/"name": "dusk", "segments": 4/"name": "dusk", "segments": 2/' "$CONFIG"
red_sequence="$(get PHASE_SEQUENCE)"
RED_SEQ='day,day,day,day,day,day,day,day,day,dusk,dusk,night,night,night,night,day'
if [ "$red_sequence" = "PHASE_SEQUENCE:$RED_SEQ" ]; then
	pass "RED: config-only proportion change moves the dusk boundary to segment 10"
else
	fail "config proportion change had no effect: '$red_sequence'"
fi

cp "$BACKUP" "$CONFIG"
green_seconds="$(get PHASE_DAY_SECONDS)"
green_sequence="$(get PHASE_SEQUENCE)"
if [ "$green_seconds" = "PHASE_DAY_SECONDS:480.000" ] && [ "$green_sequence" = "PHASE_SEQUENCE:$EXPECTED_SEQ" ]; then
	pass "GREEN: restoring config restores cadence and boundaries"
else
	fail "restoring config did not restore behavior: '$green_seconds' '$green_sequence'"
fi

# --- AC5: no cadence numbers baked into the core ---------------------------
hardcoded=$(grep -vE '^[[:space:]]*#' "$CORE" | grep -nE '480|30\.0|\b16\b' || true)
if [ -z "$hardcoded" ]; then
	pass "core source contains no hardcoded day length, segment length or segment count"
else
	fail "core hardcodes cadence: $hardcoded"
fi

# --- AC6: full suite regression --------------------------------------------
"$ROOT/tools/run_tests.sh" >"$TMP/suite.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'All tests passed' "$TMP/suite.log"; then
	pass "headless GUT suite is green"
else
	fail "GUT suite regressed (rc=$rc): $(tail -n 4 "$TMP/suite.log" | tr '\n' ' ')"
fi

printf '\nsummary: failures=%d\n' "$failures"
exit "$failures"
