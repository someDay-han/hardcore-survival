#!/usr/bin/env bash
# Ticket 12 acceptance checks. Exercises external behavior only:
#   AC1 - death without a revival item emits death + world_reset, ticket 08 intact
#   AC2 - the world state is cleared, not left recoverable
#   AC3 - no tick, fresh core or configured action brings the world back
#   AC4 - a revival item is the only exception to the wipe
#   AC5 - RED->GREEN: config-only edits move the reset event name, the reset
#         values and the preservation condition; restoring returns baseline
#   AC6 - no survival field or event name is hardcoded in the core
#   AC7 - the headless GUT suite and the existing verifiers stay green
# Any FAIL makes this script exit non-zero. Nothing is faked or ignored.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
SIM="$ROOT/config/simulation.json"
CORE="$ROOT/simulation/simulation_core.gd"
PROBE="res://tools/probe_permadeath.gd"
BACKUP="$(mktemp)"
TMP="$(mktemp -d)"
trap 'cp "$BACKUP" "$SIM" 2>/dev/null; rm -rf "$TMP" "$BACKUP"' EXIT
cp "$SIM" "$BACKUP"

failures=0
pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1" >&2; failures=$((failures + 1)); }

if [ ! -x "$GODOT" ]; then
	echo "FATAL: Godot binary not executable: $GODOT" >&2
	exit 2
fi

snapshot() {
	"$GODOT" --headless --path "$ROOT" --script "$PROBE" 2>&1 | grep '^PERMADEATH_'
}
CURRENT="$(snapshot)"
if ! printf '%s\n' "$CURRENT" | grep -q '^PERMADEATH_RESET_EVENTS:'; then
	echo "FATAL: permadeath probe produced no observations" >&2
	exit 2
fi
get() { printf '%s\n' "$CURRENT" | grep "^$1:" | head -n 1; }

# --- AC1: death event stays intact and the reset event fires ---------------
if [ "$(get PERMADEATH_DEATH_EVENTS)" = "PERMADEATH_DEATH_EVENTS:1" ] \
	&& [ "$(get PERMADEATH_RESET_EVENTS)" = "PERMADEATH_RESET_EVENTS:1" ] \
	&& [ "$(get PERMADEATH_ALT_RESET_EVENTS)" = "PERMADEATH_ALT_RESET_EVENTS:0" ] \
	&& [ "$(get PERMADEATH_RESET_TRIGGER)" = "PERMADEATH_RESET_TRIGGER:death" ]; then
	pass "death emits the ticket-08 death event and one world_reset event"
else
	fail "death/reset events wrong: $(get PERMADEATH_DEATH_EVENTS) $(get PERMADEATH_RESET_EVENTS) $(get PERMADEATH_RESET_TRIGGER)"
fi

# --- AC2: the world is cleared ---------------------------------------------
if [ "$(get PERMADEATH_ALIVE)" = "PERMADEATH_ALIVE:false" ] \
	&& [ "$(get PERMADEATH_HEALTH)" = "PERMADEATH_HEALTH:0.000" ] \
	&& [ "$(get PERMADEATH_HUNGER)" = "PERMADEATH_HUNGER:0.000" ] \
	&& [ "$(get PERMADEATH_ELAPSED)" = "PERMADEATH_ELAPSED:0.000" ] \
	&& [ "$(get PERMADEATH_PHASE)" = "PERMADEATH_PHASE:day" ]; then
	pass "the wiped world is cleared to the configured dead state"
else
	fail "world state not cleared: $(get PERMADEATH_ALIVE) $(get PERMADEATH_HEALTH) $(get PERMADEATH_ELAPSED) $(get PERMADEATH_PHASE)"
fi

# --- AC3: irreversible ------------------------------------------------------
if [ "$(get PERMADEATH_REPEAT_RESET)" = "PERMADEATH_REPEAT_RESET:0" ] \
	&& [ "$(get PERMADEATH_REPEAT_ALIVE)" = "PERMADEATH_REPEAT_ALIVE:false" ] \
	&& [ "$(get PERMADEATH_FRESH_CORE_ALIVE)" = "PERMADEATH_FRESH_CORE_ALIVE:false" ] \
	&& [ "$(get PERMADEATH_FRESH_CORE_ELAPSED)" = "PERMADEATH_FRESH_CORE_ELAPSED:0.000" ] \
	&& [ "$(get PERMADEATH_ACTION_ALIVE)" = "PERMADEATH_ACTION_ALIVE:false" ] \
	&& [ "$(get PERMADEATH_ACTION_HEALTH)" = "PERMADEATH_ACTION_HEALTH:0.000" ]; then
	pass "no tick, fresh core or configured action resurrects the wiped world"
else
	fail "wiped world was recoverable: $(get PERMADEATH_REPEAT_ALIVE) $(get PERMADEATH_FRESH_CORE_ALIVE) $(get PERMADEATH_ACTION_ALIVE) $(get PERMADEATH_ACTION_HEALTH)"
fi

# --- AC4: revival item is the only exception -------------------------------
if [ "$(get PERMADEATH_REVIVAL_RESET_EVENTS)" = "PERMADEATH_REVIVAL_RESET_EVENTS:0" ] \
	&& [ "$(get PERMADEATH_REVIVAL_ALIVE)" = "PERMADEATH_REVIVAL_ALIVE:true" ] \
	&& [ "$(get PERMADEATH_REVIVAL_HEALTH)" = "PERMADEATH_REVIVAL_HEALTH:30.000" ] \
	&& [ "$(get PERMADEATH_REVIVAL_ITEM)" = "PERMADEATH_REVIVAL_ITEM:false" ] \
	&& [ "$(get PERMADEATH_REVIVAL_ELAPSED)" = "PERMADEATH_REVIVAL_ELAPSED:46.000" ]; then
	pass "a revival item preserves the world and is consumed"
else
	fail "revival exception wrong: $(get PERMADEATH_REVIVAL_RESET_EVENTS) $(get PERMADEATH_REVIVAL_ALIVE) $(get PERMADEATH_REVIVAL_HEALTH) $(get PERMADEATH_REVIVAL_ELAPSED)"
fi

# --- AC4b: the exception is reachable through a real, costly action ---------
if [ "$(get PERMADEATH_GRANT_WITHOUT_COST)" = "PERMADEATH_GRANT_WITHOUT_COST:0" ] \
	&& [ "$(get PERMADEATH_GRANT_HAS_ITEM)" = "PERMADEATH_GRANT_HAS_ITEM:1" ] \
	&& [ "$(get PERMADEATH_GRANT_BOARDS_LEFT)" = "PERMADEATH_GRANT_BOARDS_LEFT:0.000" ] \
	&& [ "$(get PERMADEATH_GRANT_EVENT)" = "PERMADEATH_GRANT_EVENT:1" ] \
	&& [ "$(get PERMADEATH_GRANT_RESET_EVENTS)" = "PERMADEATH_GRANT_RESET_EVENTS:0" ] \
	&& [ "$(get PERMADEATH_GRANT_ALIVE)" = "PERMADEATH_GRANT_ALIVE:true" ]; then
	pass "a config-driven costly action grants a working revival item"
else
	fail "revival grant unreachable or ineffective: $(get PERMADEATH_GRANT_HAS_ITEM) $(get PERMADEATH_GRANT_BOARDS_LEFT) $(get PERMADEATH_GRANT_RESET_EVENTS)"
fi

# --- AC5: RED -> GREEN by editing config only ------------------------------
green_reset="$(get PERMADEATH_RESET_EVENTS)"
green_alt="$(get PERMADEATH_ALT_RESET_EVENTS)"
green_health="$(get PERMADEATH_HEALTH)"
green_revival_reset="$(get PERMADEATH_REVIVAL_RESET_EVENTS)"
green_revival_alive="$(get PERMADEATH_REVIVAL_ALIVE)"
green_revival_health="$(get PERMADEATH_REVIVAL_HEALTH)"
green_grant="$(get PERMADEATH_GRANT_HAS_ITEM)"

# RED 1: rename the configured reset event; the emitted event must follow it.
sed -i 's/"emit_event": "world_reset"/"emit_event": "world_wiped"/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get PERMADEATH_RESET_EVENTS)" = "PERMADEATH_RESET_EVENTS:0" ] \
	&& [ "$(get PERMADEATH_ALT_RESET_EVENTS)" = "PERMADEATH_ALT_RESET_EVENTS:1" ] \
	&& [ "$(get PERMADEATH_RESET_EVENTS)" != "$green_reset" ]; then
	pass "RED: config-only event-name edit changes the emitted event"
else
	fail "reset event name did not follow config: $(get PERMADEATH_RESET_EVENTS) $(get PERMADEATH_ALT_RESET_EVENTS)"
fi

# RED 2: change a reset value; the cleared world must show the new value.
cp "$BACKUP" "$SIM"
sed -i 's/"health": 0.0/"health": 9.0/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get PERMADEATH_HEALTH)" = "PERMADEATH_HEALTH:9.000" ] \
	&& [ "$(get PERMADEATH_HEALTH)" != "$green_health" ]; then
	pass "RED: config-only reset-value edit changes the wiped world state"
else
	fail "reset value did not follow config: $(get PERMADEATH_HEALTH)"
fi

# RED 3: change the preservation patch; the revived state must follow it.
cp "$BACKUP" "$SIM"
sed -i 's/"health": 30.0/"health": 7.0/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get PERMADEATH_REVIVAL_HEALTH)" = "PERMADEATH_REVIVAL_HEALTH:7.000" ] \
	&& [ "$(get PERMADEATH_REVIVAL_HEALTH)" != "$green_revival_health" ] \
	&& [ "$(get PERMADEATH_REVIVAL_RESET_EVENTS)" = "$green_revival_reset" ]; then
	pass "RED: config-only preservation edit changes the revived state"
else
	fail "revival patch did not follow config: $(get PERMADEATH_REVIVAL_HEALTH)"
fi

# RED 4: raise only the grant cost; the same crafted boards no longer suffice.
cp "$BACKUP" "$SIM"
sed -i 's/"key": "board", "amount": 2.0/"key": "board", "amount": 3.0/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get PERMADEATH_GRANT_HAS_ITEM)" = "PERMADEATH_GRANT_HAS_ITEM:0" ] \
	&& [ "$(get PERMADEATH_GRANT_HAS_ITEM)" != "$green_grant" ]; then
	pass "RED: config-only cost edit makes the revival item unaffordable"
else
	fail "grant cost edit did not change reachability: $(get PERMADEATH_GRANT_HAS_ITEM)"
fi

# GREEN: restore the config; every observation returns to baseline.
cp "$BACKUP" "$SIM"
CURRENT="$(snapshot)"
if [ "$(get PERMADEATH_RESET_EVENTS)" = "$green_reset" ] \
	&& [ "$(get PERMADEATH_ALT_RESET_EVENTS)" = "$green_alt" ] \
	&& [ "$(get PERMADEATH_HEALTH)" = "$green_health" ] \
	&& [ "$(get PERMADEATH_REVIVAL_RESET_EVENTS)" = "$green_revival_reset" ] \
	&& [ "$(get PERMADEATH_REVIVAL_ALIVE)" = "$green_revival_alive" ] \
	&& [ "$(get PERMADEATH_REVIVAL_HEALTH)" = "$green_revival_health" ] \
	&& [ "$(get PERMADEATH_GRANT_HAS_ITEM)" = "$green_grant" ]; then
	pass "GREEN: restoring the config restores every observed behavior"
else
	fail "restoring config did not restore behavior: $(get PERMADEATH_RESET_EVENTS) $(get PERMADEATH_HEALTH) $(get PERMADEATH_REVIVAL_RESET_EVENTS)"
fi

# --- AC6: config owns the field and event names -----------------------------
hardcoded=$(grep -vE '^[[:space:]]*#' "$CORE" | grep -nE '\bworld_reset\b|\bworld_wiped\b|\bis_alive\b|\bhas_revival_item\b|\bhealth\b|\bhunger\b' || true)
if [ -z "$hardcoded" ]; then
	pass "core hardcodes no permadeath field or event name"
else
	fail "permadeath names hardcoded in logic: $hardcoded"
fi

# --- AC7: full regression ---------------------------------------------------
"$ROOT/tools/run_tests.sh" >"$TMP/suite.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'All tests passed' "$TMP/suite.log"; then
	pass "headless GUT suite is green"
else
	fail "GUT suite regressed (rc=$rc): $(tail -n 4 "$TMP/suite.log" | tr '\n' ' ')"
fi

for verifier in verify_health verify_hunger verify_simulation_core verify_day_night_phase verify_day_night_visual; do
	"$ROOT/tools/$verifier.sh" >"$TMP/$verifier.log" 2>&1
	rc=$?
	if [ "$rc" -eq 0 ] && ! grep -q '^FAIL' "$TMP/$verifier.log"; then
		pass "$verifier still green"
	else
		fail "$verifier regressed (rc=$rc): $(tail -n 4 "$TMP/$verifier.log" | tr '\n' ' ')"
	fi
done

printf '\nsummary: failures=%d\n' "$failures"
exit "$failures"
