#!/usr/bin/env bash
# Ticket 14 acceptance checks. Exercises external behavior only:
#   AC1 - a new game has an empty core-owned inventory; field/key/amount come from config
#   AC2 - the gather action adds the configured resource and repeated gathers accumulate
#   AC3 - the core keeps inventory through tick and never mutates the caller's state
#   AC4 - RED->GREEN: config-only edits change the gathered resource/amount;
#         restoring the config returns every observation
#   AC5 - no gathering numbers or resource names are hardcoded in core/view,
#         and the view does not own or mutate inventory
#   AC6 - the headless GUT suite and every existing verifier stay green
# Any FAIL makes this script exit non-zero. Nothing is faked or ignored.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
SIM="$ROOT/config/simulation.json"
CORE="$ROOT/simulation/simulation_core.gd"
VIEW="$ROOT/scripts/day_night_view.gd"
PROBE="res://tools/probe_gathering.gd"
BACKUP_S="$(mktemp)"
TMP="$(mktemp -d)"
trap 'cp "$BACKUP_S" "$SIM" 2>/dev/null; rm -rf "$TMP" "$BACKUP_S"' EXIT
cp "$SIM" "$BACKUP_S"

failures=0
pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1" >&2; failures=$((failures + 1)); }

if [ ! -x "$GODOT" ]; then
	echo "FATAL: Godot binary not executable: $GODOT" >&2
	exit 2
fi

snapshot() {
	"$GODOT" --headless --path "$ROOT" --script "$PROBE" 2>&1 | grep '^GATHER_'
}
CURRENT="$(snapshot)"
if ! printf '%s\n' "$CURRENT" | grep -q '^GATHER_FIELD:'; then
	echo "FATAL: gathering probe produced no observations" >&2
	exit 2
fi
get() { printf '%s\n' "$CURRENT" | grep "^$1:" | head -n 1; }

# --- AC1: core-owned inventory shape and config-sourced identity -----------
if [ "$(get GATHER_FIELD)" = "GATHER_FIELD:inventory" ] \
	&& [ "$(get GATHER_KEY)" = "GATHER_KEY:wood" ] \
	&& [ "$(get GATHER_AMOUNT)" = "GATHER_AMOUNT:2.00000" ] \
	&& [ "$(get GATHER_INITIAL)" = "GATHER_INITIAL:0.000" ]; then
	pass "inventory is core state, starts empty, and field/key/amount come from config"
else
	fail "initial inventory wrong: $(get GATHER_FIELD) $(get GATHER_KEY) $(get GATHER_AMOUNT) $(get GATHER_INITIAL)"
fi

# --- AC2: gather adds the resource and accumulates -------------------------
if [ "$(get GATHER_ONCE)" = "GATHER_ONCE:2.000" ] \
	&& [ "$(get GATHER_TWICE)" = "GATHER_TWICE:4.000" ]; then
	pass "gather adds the configured two wood and a second gather accumulates"
else
	fail "gather amounts wrong: $(get GATHER_ONCE) $(get GATHER_TWICE)"
fi

# --- AC3: the core maintains inventory through the whole lifecycle ---------
if [ "$(get GATHER_AFTER_TICK)" = "GATHER_AFTER_TICK:4.000" ] \
	&& [ "$(get GATHER_CALLER_UNCHANGED)" = "GATHER_CALLER_UNCHANGED:0.000" ]; then
	pass "the core keeps inventory through tick and does not mutate the caller's state"
else
	fail "core lifecycle wrong: $(get GATHER_AFTER_TICK) $(get GATHER_CALLER_UNCHANGED)"
fi

# --- AC4: RED -> GREEN through config only ---------------------------------
green_key="$(get GATHER_KEY)"
green_once="$(get GATHER_ONCE)"
green_twice="$(get GATHER_TWICE)"

# RED 1: change only the amount; the same action must add the new amount.
sed -i 's/"amount": 2.0/"amount": 6.0/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get GATHER_ONCE)" = "GATHER_ONCE:6.000" ] \
	&& [ "$(get GATHER_TWICE)" = "GATHER_TWICE:12.000" ] \
	&& [ "$(get GATHER_ONCE)" != "$green_once" ] \
	&& [ "$(get GATHER_TWICE)" != "$green_twice" ]; then
	pass "RED: config-only amount edit changes what the gather action adds"
else
	fail "amount config edit did not change gathering: $(get GATHER_ONCE) $(get GATHER_TWICE)"
fi

# RED 2: change only the resource key; a different inventory entry must grow.
cp "$BACKUP_S" "$SIM"
sed -i 's/"key": "wood"/"key": "stone"/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get GATHER_KEY)" = "GATHER_KEY:stone" ] \
	&& [ "$(get GATHER_KEY)" != "$green_key" ] \
	&& [ "$(get GATHER_ONCE)" = "GATHER_ONCE:2.000" ] \
	&& [ "$(get GATHER_OLD_KEY)" = "GATHER_OLD_KEY:0.000" ]; then
	pass "RED: config-only key edit switches the gathered resource without code changes"
else
	fail "key config edit did not switch resource: $(get GATHER_KEY) $(get GATHER_ONCE) $(get GATHER_OLD_KEY)"
fi

# GREEN: restore the config; every observation returns to baseline.
cp "$BACKUP_S" "$SIM"
CURRENT="$(snapshot)"
if [ "$(get GATHER_KEY)" = "$green_key" ] \
	&& [ "$(get GATHER_ONCE)" = "$green_once" ] \
	&& [ "$(get GATHER_TWICE)" = "$green_twice" ]; then
	pass "GREEN: restoring the config restores every observed behavior"
else
	fail "restoring config did not restore behavior: $(get GATHER_KEY) $(get GATHER_ONCE) $(get GATHER_TWICE)"
fi

# --- AC5: no gathering values or resource names baked into logic -----------
hardcoded=$(grep -vE '^[[:space:]]*#' "$CORE" "$VIEW" | grep -nE '"inventory"|"wood"|"stone"|\b2\.0\b|\b4\.0\b|\b6\.0\b|\b7\.0\b' || true)
if [ -z "$hardcoded" ]; then
	pass "core and view contain no hardcoded gathering numbers or resource names"
else
	fail "gathering values hardcoded in logic: $hardcoded"
fi
view_owns=$(grep -vE '^[[:space:]]*#' "$VIEW" | grep -niE 'inventory|gather' || true)
if [ -z "$view_owns" ]; then
	pass "the view neither owns nor mutates inventory (core-only state)"
else
	fail "view contains inventory/gather logic: $view_owns"
fi

# --- AC6: full regression ---------------------------------------------------
"$ROOT/tools/run_tests.sh" >"$TMP/suite.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'All tests passed' "$TMP/suite.log"; then
	pass "headless GUT suite is green"
else
	fail "GUT suite regressed (rc=$rc): $(tail -n 4 "$TMP/suite.log" | tr '\n' ' ')"
fi

for verifier in verify_skeleton verify_test_harness verify_simulation_core verify_day_night_phase verify_day_night_visual verify_hunger verify_health verify_ci verify_release; do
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
