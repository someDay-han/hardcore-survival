#!/usr/bin/env bash
# Ticket 11 acceptance checks. Exercises external behavior only, through the
# single tick(state, delta) seam:
#   AC1 - shadow creatures appear at 15% of the cap and attack
#   AC2 - they disperse only at 17.5% of the cap, with a hysteresis band
#   AC3 - the attack costs configured health and stops once they disperse
#   AC4 - RED->GREEN: config-only edits move both thresholds and the damage
#   AC5 - no shadow numbers are hardcoded in the core or the view
#   AC6 - the headless GUT suite stays green
# Any FAIL makes this script exit non-zero. Nothing is faked or ignored.
# Other verifiers are intentionally not re-run here: verify_sanity already
# auto-discovers every verify_*.sh script, so re-running them here would recurse.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
SIM="$ROOT/config/simulation.json"
CORE="$ROOT/simulation/simulation_core.gd"
VIEW="$ROOT/scripts/day_night_view.gd"
PROBE="res://tools/probe_shadow.gd"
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
	"$GODOT" --headless --path "$ROOT" --script "$PROBE" 2>&1 | grep '^SHADOW_'
}
CURRENT="$(snapshot)"
if ! printf '%s\n' "$CURRENT" | grep -q '^SHADOW_APPEAR_THRESHOLD:'; then
	echo "FATAL: shadow probe produced no observations" >&2
	exit 2
fi
get() { printf '%s\n' "$CURRENT" | grep "^$1:" | head -n 1; }

# --- AC1: appear threshold and attack --------------------------------------
if [ "$(get SHADOW_APPEAR_THRESHOLD)" = "SHADOW_APPEAR_THRESHOLD:15.00000" ] \
	&& [ "$(get SHADOW_CLEAR_THRESHOLD)" = "SHADOW_CLEAR_THRESHOLD:17.50000" ]; then
	pass "thresholds are 15% and 17.5% of the configured sanity cap"
else
	fail "thresholds wrong: '$(get SHADOW_APPEAR_THRESHOLD)' '$(get SHADOW_CLEAR_THRESHOLD)'"
fi
if [ "$(get SHADOW_APPEAR_AT_15)" = "SHADOW_APPEAR_AT_15:1" ] \
	&& [ "$(get SHADOW_APPEAR_BELOW_15)" = "SHADOW_APPEAR_BELOW_15:1" ] \
	&& [ "$(get SHADOW_ATTACK_WHEN_ACTIVE)" = "SHADOW_ATTACK_WHEN_ACTIVE:1" ]; then
	pass "shadows materialize at and below the appear threshold and attack"
else
	fail "appear behavior wrong: '$(get SHADOW_APPEAR_AT_15)' '$(get SHADOW_ATTACK_WHEN_ACTIVE)'"
fi

# --- AC2: clear threshold and hysteresis -----------------------------------
if [ "$(get SHADOW_CLEAR_AT_17_5)" = "SHADOW_CLEAR_AT_17_5:0" ] \
	&& [ "$(get SHADOW_ATTACK_WHEN_GONE)" = "SHADOW_ATTACK_WHEN_GONE:0" ]; then
	pass "shadows disperse at the clear threshold and stop attacking"
else
	fail "clear behavior wrong: '$(get SHADOW_CLEAR_AT_17_5)' '$(get SHADOW_ATTACK_WHEN_GONE)'"
fi
if [ "$(get SHADOW_PERSIST_IN_BAND)" = "SHADOW_PERSIST_IN_BAND:1" ] \
	&& [ "$(get SHADOW_EARLY_IN_BAND)" = "SHADOW_EARLY_IN_BAND:0" ]; then
	pass "the band between thresholds preserves the previous shadow state"
else
	fail "hysteresis wrong: '$(get SHADOW_PERSIST_IN_BAND)' '$(get SHADOW_EARLY_IN_BAND)'"
fi

# --- AC3: real health cost ---------------------------------------------------
if [ "$(get SHADOW_ATTACK_PER_MIN)" = "SHADOW_ATTACK_PER_MIN:-30.00000" ] \
	&& [ "$(get SHADOW_HEALTH_1S)" = "SHADOW_HEALTH_1S:99.500" ]; then
	pass "shadow attack costs the configured health while active"
else
	fail "shadow attack health cost wrong: '$(get SHADOW_ATTACK_PER_MIN)' '$(get SHADOW_HEALTH_1S)'"
fi

# --- AC4: RED -> GREEN by editing config only -------------------------------
green_appear="$(get SHADOW_APPEAR_AT_15)"
green_clear="$(get SHADOW_CLEAR_AT_17_5)"
green_health="$(get SHADOW_HEALTH_1S)"

# RED 1: change only the ratios; both observations follow the config.
sed -i 's/"set_ratio": 0\.15/"set_ratio": 0.1/' "$SIM"
sed -i 's/"clear_ratio": 0\.175/"clear_ratio": 0.125/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get SHADOW_APPEAR_THRESHOLD)" = "SHADOW_APPEAR_THRESHOLD:10.00000" ] \
	&& [ "$(get SHADOW_APPEAR_AT_15)" = "SHADOW_APPEAR_AT_15:0" ] \
	&& [ "$(get SHADOW_APPEAR_AT_15)" != "$green_appear" ]; then
	pass "RED: config-only ratio edits move the materialize threshold to 10"
else
	fail "ratio edits did not change behavior: '$(get SHADOW_APPEAR_THRESHOLD)' '$(get SHADOW_APPEAR_AT_15)'"
fi

# RED 2: change only the clear ratio; the disperse threshold follows it.
cp "$BACKUP" "$SIM"
sed -i 's/"clear_ratio": 0\.175/"clear_ratio": 0.2/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get SHADOW_CLEAR_THRESHOLD)" = "SHADOW_CLEAR_THRESHOLD:20.00000" ] \
	&& [ "$(get SHADOW_CLEAR_AT_17_5)" = "SHADOW_CLEAR_AT_17_5:1" ] \
	&& [ "$(get SHADOW_CLEAR_AT_17_5)" != "$green_clear" ]; then
	pass "RED: config-only clear-ratio edit moves the disperse threshold to 20"
else
	fail "clear ratio edit did not change behavior: '$(get SHADOW_CLEAR_THRESHOLD)' '$(get SHADOW_CLEAR_AT_17_5)'"
fi

# RED 3: change only the attack damage; the health cost follows the config.
cp "$BACKUP" "$SIM"
sed -i 's/"per_second": -0\.5/"per_second": -1.0/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get SHADOW_ATTACK_PER_MIN)" = "SHADOW_ATTACK_PER_MIN:-60.00000" ] \
	&& [ "$(get SHADOW_HEALTH_1S)" = "SHADOW_HEALTH_1S:99.000" ] \
	&& [ "$(get SHADOW_HEALTH_1S)" != "$green_health" ]; then
	pass "RED: config-only damage edit doubles the shadow attack health cost"
else
	fail "damage edit did not change health cost: '$(get SHADOW_ATTACK_PER_MIN)' '$(get SHADOW_HEALTH_1S)'"
fi

# GREEN: restore the config; every observation returns to baseline.
cp "$BACKUP" "$SIM"
CURRENT="$(snapshot)"
if [ "$(get SHADOW_APPEAR_AT_15)" = "$green_appear" ] \
	&& [ "$(get SHADOW_CLEAR_AT_17_5)" = "$green_clear" ] \
	&& [ "$(get SHADOW_HEALTH_1S)" = "$green_health" ]; then
	pass "GREEN: restoring the config restores every observed behavior"
else
	fail "restoring config did not restore behavior: $(get SHADOW_APPEAR_AT_15) $(get SHADOW_CLEAR_AT_17_5) $(get SHADOW_HEALTH_1S)"
fi

# --- AC5: no shadow numbers baked into logic -------------------------------
hardcoded=$(grep -vE '^[[:space:]]*#' "$CORE" "$VIEW" | grep -nE '\b0\.15\b|\b0\.175\b|\b15\b|\b17\.5\b' || true)
if [ -z "$hardcoded" ]; then
	pass "core and view contain no hardcoded shadow threshold numbers"
else
	fail "shadow numbers hardcoded in logic: $hardcoded"
fi

# --- AC6: full GUT regression -----------------------------------------------
"$ROOT/tools/run_tests.sh" >"$TMP/suite.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'All tests passed' "$TMP/suite.log"; then
	pass "headless GUT suite is green"
else
	fail "GUT suite regressed (rc=$rc): $(tail -n 4 "$TMP/suite.log" | tr '\n' ' ')"
fi

printf '\nsummary: failures=%d\n' "$failures"
exit "$failures"
