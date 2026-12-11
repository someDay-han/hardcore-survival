#!/usr/bin/env bash
# Ticket 13 acceptance checks. Exercises external behavior only:
#   AC1 - a world survives save/load with exact round-trip equality
#   AC2 - a permadead (reset) world stays dead and inert after reload
#   AC3 - missing/corrupt/foreign saves are explicit errors, never a fallback
#   AC4 - RED->GREEN: deliberately injecting a silent fallback or a broken
#         boolean encoding makes the observations fail; restoring goes green
#   AC5 - the boundary owns no survival field and calls no paid service
#   AC6 - the headless GUT suite stays green (existing verifiers are run
#         once each by the caller; several of them cascade into one another)
# Any FAIL makes this script exit non-zero. Nothing is faked or ignored.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
SAVE="$ROOT/simulation/save_load.gd"
PROBE="res://tools/probe_save_load.gd"
BACKUP="$(mktemp)"
TMP="$(mktemp -d)"
trap 'cp "$BACKUP" "$SAVE" 2>/dev/null; rm -rf "$TMP" "$BACKUP"' EXIT
cp "$SAVE" "$BACKUP"

failures=0
pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1" >&2; failures=$((failures + 1)); }

if [ ! -x "$GODOT" ]; then
	echo "FATAL: Godot binary not executable: $GODOT" >&2
	exit 2
fi

snapshot() {
	timeout 90s "$GODOT" --headless --path "$ROOT" --script "$PROBE" -- "$TMP" 2>&1 | grep '^SAVELOAD_'
}
CURRENT="$(snapshot)"
if ! printf '%s\n' "$CURRENT" | grep -q '^SAVELOAD_ROUNDTRIP_EQUAL:'; then
	echo "FATAL: save/load probe produced no observations" >&2
	printf '%s\n' "$CURRENT" >&2
	exit 2
fi
get() { printf '%s\n' "$CURRENT" | grep "^SAVELOAD_$1:" | head -n 1; }

check_roundtrip() {
	if [ "$(get ROUNDTRIP_EQUAL)" = "SAVELOAD_ROUNDTRIP_EQUAL:true" ] \
		&& [ "$(get SAVE_OK)" = "SAVELOAD_SAVE_OK:true" ] \
		&& [ "$(get ELAPSED)" = "SAVELOAD_ELAPSED:42.000" ] \
		&& [ "$(get SEGMENT_TYPE)" = "SAVELOAD_SEGMENT_TYPE:int" ] \
		&& [ "$(get PHASE)" = "SAVELOAD_PHASE:night" ] \
		&& [ "$(get IS_ALIVE)" = "SAVELOAD_IS_ALIVE:true" ] \
		&& [ "$(get WOOD)" = "SAVELOAD_WOOD:3.000" ]; then
		pass "AC1: every field round trips exactly, including int and nested data"
	else
		fail "AC1 round trip wrong: $(get ROUNDTRIP_EQUAL) $(get SEGMENT_TYPE) $(get ELAPSED) $(get WOOD)"
	fi
}

check_permadeath() {
	if [ "$(get DEAD_SAVE_OK)" = "SAVELOAD_DEAD_SAVE_OK:true" ] \
		&& [ "$(get DEAD_EQUAL)" = "SAVELOAD_DEAD_EQUAL:true" ] \
		&& [ "$(get DEAD_ALIVE)" = "SAVELOAD_DEAD_ALIVE:false" ] \
		&& [ "$(get DEAD_HEALTH)" = "SAVELOAD_DEAD_HEALTH:0.000" ] \
		&& [ "$(get DEAD_ELAPSED)" = "SAVELOAD_DEAD_ELAPSED:0.000" ] \
		&& [ "$(get DEAD_PHASE)" = "SAVELOAD_DEAD_PHASE:day" ] \
		&& [ "$(get DEAD_TICK_ALIVE)" = "SAVELOAD_DEAD_TICK_ALIVE:false" ] \
		&& [ "$(get DEAD_RESET_EVENTS)" = "SAVELOAD_DEAD_RESET_EVENTS:0" ] \
		&& [ "$(get DEAD_ACTION_HEALTH)" = "SAVELOAD_DEAD_ACTION_HEALTH:0.000" ]; then
		pass "AC2: a reloaded wiped world stays empty, dead and inert"
	else
		fail "AC2 permadeath wrong: $(get DEAD_ALIVE) $(get DEAD_HEALTH) $(get DEAD_RESET_EVENTS) $(get DEAD_ACTION_HEALTH)"
	fi
}

check_errors() {
	if [ "$(get MISSING_NULL)" = "SAVELOAD_MISSING_NULL:true" ] \
		&& [ "$(get CORRUPT_NULL)" = "SAVELOAD_CORRUPT_NULL:true" ] \
		&& [ "$(get FOREIGN_NULL)" = "SAVELOAD_FOREIGN_NULL:true" ] \
		&& [ "$(get WRONGTYPE_NULL)" = "SAVELOAD_WRONGTYPE_NULL:true" ] \
		&& [ "$(get UNWRITABLE_FALSE)" = "SAVELOAD_UNWRITABLE_FALSE:true" ]; then
		pass "AC3: bad saves and bad paths are explicit errors, not silent fallbacks"
	else
		fail "AC3 error handling wrong: $(get MISSING_NULL) $(get CORRUPT_NULL) $(get FOREIGN_NULL) $(get WRONGTYPE_NULL) $(get UNWRITABLE_FALSE)"
	fi
}

# --- baseline ---------------------------------------------------------------
check_roundtrip
check_permadeath
check_errors

# --- AC4: RED -> GREEN by fault injection -----------------------------------
# RED 1: turn every declared failure into a silent fallback. The verifier must
# notice that missing/corrupt saves no longer report an explicit error.
cp "$BACKUP" "$SAVE"
sed -i 's/return null/return {}/g' "$SAVE"
CURRENT="$(snapshot)"
if [ "$(get MISSING_NULL)" = "SAVELOAD_MISSING_NULL:true" ] \
	|| [ "$(get CORRUPT_NULL)" = "SAVELOAD_CORRUPT_NULL:true" ]; then
	fail "RED 1: silent fallback was not detected"
else
	pass "RED 1: a silent fallback on failed load is detected"
fi
cp "$BACKUP" "$SAVE"

# RED 2: break boolean encoding so a dead world reloads as something else.
# The verifier must notice that permadeath no longer survives serialization.
cp "$BACKUP" "$SAVE"
sed -i 's/"t": "b", "v": value/"t": "i", "v": value/' "$SAVE"
CURRENT="$(snapshot)"
if [ "$(get DEAD_ALIVE)" = "SAVELOAD_DEAD_ALIVE:false" ]; then
	fail "RED 2: broken permadeath serialization was not detected"
else
	pass "RED 2: broken permadeath serialization is detected"
fi
cp "$BACKUP" "$SAVE"

# GREEN: the restored boundary satisfies every acceptance check again.
CURRENT="$(snapshot)"
check_roundtrip
check_permadeath
check_errors

# --- AC5: no hardcoded survival field or paid service in the boundary -------
hardcoded="$(grep -vE '^[[:space:]]*#' "$SAVE" | grep -nE '\b(health|hunger|sanity|is_alive|inventory|has_revival_item|elapsed|day_time|phase)\b' || true)"
if [ -z "$hardcoded" ]; then
	pass "AC5: the boundary names no survival field (all shape comes from config)"
else
	fail "AC5: survival field hardcoded in the save/load boundary: $hardcoded"
fi
if ! grep -qiE 'https?://|api[_-]?key|stripe|paypal' "$SAVE"; then
	pass "AC5: no network or paid-service dependency in the boundary"
else
	fail "AC5: network or paid-service reference found in the boundary"
fi

# --- AC6: regression --------------------------------------------------------
"$ROOT/tools/run_tests.sh" >"$TMP/suite.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'All tests passed' "$TMP/suite.log"; then
	pass "headless GUT suite is green"
else
	fail "GUT suite regressed (rc=$rc): $(tail -n 4 "$TMP/suite.log" | tr '\n' ' ')"
fi

printf '\nsummary: failures=%d\n' "$failures"
exit "$failures"
