#!/usr/bin/env bash
# Ticket 08 acceptance checks. Exercises external behavior only:
#   AC1 - full health from config, verified 1.25/s damage only at zero hunger
#   AC2 - eat restores hunger/stops damage, health floors at zero with one death event
#   AC3 - the real scene's health bar reflects core state and keeps no local timer
#   AC4 - RED->GREEN: config-only edits change the damage rate and flip the
#         hunger=0 boundary; restoring the configs returns every observation
#   AC5 - no survival numbers are hardcoded in the core or the view
#   AC6 - the headless GUT suite and the existing verifiers stay green
# Any FAIL makes this script exit non-zero. Nothing is faked or ignored.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
SIM="$ROOT/config/simulation.json"
VISUALS="$ROOT/config/health_visuals.json"
CORE="$ROOT/simulation/simulation_core.gd"
VIEW="$ROOT/scripts/day_night_view.gd"
PROBE="res://tools/probe_health.gd"
BACKUP_S="$(mktemp)"
BACKUP_V="$(mktemp)"
TMP="$(mktemp -d)"
trap 'cp "$BACKUP_S" "$SIM" 2>/dev/null; cp "$BACKUP_V" "$VISUALS" 2>/dev/null; rm -rf "$TMP" "$BACKUP_S" "$BACKUP_V"' EXIT
cp "$SIM" "$BACKUP_S"
cp "$VISUALS" "$BACKUP_V"

failures=0
pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1" >&2; failures=$((failures + 1)); }

if [ ! -x "$GODOT" ]; then
	echo "FATAL: Godot binary not executable: $GODOT" >&2
	exit 2
fi

snapshot() {
	"$GODOT" --headless --path "$ROOT" --script "$PROBE" 2>&1 | grep '^HEALTH_'
}
CURRENT="$(snapshot)"
if ! printf '%s\n' "$CURRENT" | grep -q '^HEALTH_INITIAL:'; then
	echo "FATAL: health probe produced no observations" >&2
	exit 2
fi
get() { printf '%s\n' "$CURRENT" | grep "^$1:" | head -n 1; }

# --- AC1: full health and the verified starvation rate ---------------------
if [ "$(get HEALTH_INITIAL)" = "HEALTH_INITIAL:100.000" ] \
	&& [ "$(get HEALTH_CAP)" = "HEALTH_CAP:100.000" ]; then
	pass "health starts full and the cap comes from config"
else
	fail "initial health/cap wrong: '$(get HEALTH_INITIAL)' '$(get HEALTH_CAP)'"
fi
if [ "$(get HEALTH_DAMAGE_RATE)" = "HEALTH_DAMAGE_RATE:-1.25000" ] \
	&& [ "$(get HEALTH_STARVE_1S)" = "HEALTH_STARVE_1S:98.750" ] \
	&& [ "$(get HEALTH_STARVE_4S)" = "HEALTH_STARVE_4S:95.000" ]; then
	pass "starvation drains health at the verified 1.25/s rate"
else
	fail "starvation rate wrong: '$(get HEALTH_DAMAGE_RATE)' '$(get HEALTH_STARVE_1S)' '$(get HEALTH_STARVE_4S)'"
fi
if [ "$(get HEALTH_FED_4S)" = "HEALTH_FED_4S:100.000" ]; then
	pass "a fed state suffers no health loss"
else
	fail "fed state lost health: '$(get HEALTH_FED_4S)'"
fi
if [ "$(get HEALTH_BOUNDARY_ABOVE)" = "HEALTH_BOUNDARY_ABOVE:100.000" ] \
	&& [ "$(get HEALTH_BOUNDARY_ZERO)" = "HEALTH_BOUNDARY_ZERO:95.000" ]; then
	pass "damage flips on only at exactly zero hunger"
else
	fail "boundary wrong: '$(get HEALTH_BOUNDARY_ABOVE)' '$(get HEALTH_BOUNDARY_ZERO)'"
fi

# --- AC2: eat action, stop-loss and death event ----------------------------
if [ "$(get HEALTH_EAT_HUNGER)" = "HEALTH_EAT_HUNGER:50.000" ] \
	&& [ "$(get HEALTH_EAT_HEALTH)" = "HEALTH_EAT_HEALTH:95.000" ] \
	&& [ "$(get HEALTH_AFTER_EAT_4S)" = "HEALTH_AFTER_EAT_4S:95.000" ]; then
	pass "eating raises hunger, regens health and stops the loss"
else
	fail "eat action wrong: '$(get HEALTH_EAT_HUNGER)' '$(get HEALTH_EAT_HEALTH)' '$(get HEALTH_AFTER_EAT_4S)'"
fi
if [ "$(get HEALTH_FLOOR)" = "HEALTH_FLOOR:0.000" ] \
	&& [ "$(get HEALTH_DEATH_EVENTS)" = "HEALTH_DEATH_EVENTS:1" ] \
	&& [ "$(get HEALTH_DEATH_REPEAT)" = "HEALTH_DEATH_REPEAT:0" ]; then
	pass "health floors at zero and emits exactly one death event"
else
	fail "floor/death wrong: '$(get HEALTH_FLOOR)' '$(get HEALTH_DEATH_EVENTS)' '$(get HEALTH_DEATH_REPEAT)'"
fi

# --- AC3: the bar renders core state, with no timer of its own -------------
if [ "$(get HEALTH_BAR_VALUE)" = "HEALTH_BAR_VALUE:50.000" ] \
	&& [ "$(get HEALTH_BAR_RATIO)" = "HEALTH_BAR_RATIO:0.50000" ] \
	&& [ "$(get HEALTH_BAR_CAP)" = "HEALTH_BAR_CAP:100.000" ] \
	&& [ "$(get HEALTH_BAR_FILL)" = "HEALTH_BAR_FILL:200.000" ] \
	&& [ "$(get HEALTH_BAR_LABEL)" = "HEALTH_BAR_LABEL:HEALTH 50 / 100" ]; then
	pass "the bar renders the handed-in core state (value, ratio, fill, label)"
else
	fail "bar readout wrong: $(get HEALTH_BAR_VALUE) $(get HEALTH_BAR_RATIO) $(get HEALTH_BAR_CAP) $(get HEALTH_BAR_FILL) $(get HEALTH_BAR_LABEL)"
fi

# --- AC4: RED -> GREEN by editing config only ------------------------------
green_rate="$(get HEALTH_STARVE_4S)"
green_above="$(get HEALTH_BOUNDARY_ABOVE)"
green_zero="$(get HEALTH_BOUNDARY_ZERO)"
green_eat_hunger="$(get HEALTH_EAT_HUNGER)"
green_eat_health="$(get HEALTH_EAT_HEALTH)"

# RED 1: change the damage rate; the same tick must drain twice as fast.
sed -i 's/"per_second": -1.25/"per_second": -2.5/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get HEALTH_STARVE_4S)" = "HEALTH_STARVE_4S:90.000" ] \
	&& [ "$(get HEALTH_STARVE_4S)" != "$green_rate" ]; then
	pass "RED: config-only rate edit changes starvation damage (5 -> 10 per 4s)"
else
	fail "rate config edit did not change damage: '$(get HEALTH_STARVE_4S)'"
fi

# RED 2: change the boundary operator; the damage gate must flip at both sides.
cp "$BACKUP_S" "$SIM"
sed -i 's/"op": "equals"/"op": "above"/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get HEALTH_BOUNDARY_ABOVE)" = "HEALTH_BOUNDARY_ABOVE:95.000" ] \
	&& [ "$(get HEALTH_BOUNDARY_ZERO)" = "HEALTH_BOUNDARY_ZERO:100.000" ] \
	&& [ "$(get HEALTH_BOUNDARY_ABOVE)" != "$green_above" ] \
	&& [ "$(get HEALTH_BOUNDARY_ZERO)" != "$green_zero" ]; then
	pass "RED: config-only operator edit flips the zero-hunger damage boundary"
else
	fail "boundary config edit did not flip damage: '$(get HEALTH_BOUNDARY_ABOVE)' '$(get HEALTH_BOUNDARY_ZERO)'"
fi

# RED 3: change the eat amounts; the action must follow the config.
cp "$BACKUP_S" "$SIM"
sed -i 's/"delta": 50.0/"delta": 70.0/' "$SIM"
sed -i 's/"delta": 5.0/"delta": 8.0/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get HEALTH_EAT_HUNGER)" = "HEALTH_EAT_HUNGER:70.000" ] \
	&& [ "$(get HEALTH_EAT_HEALTH)" = "HEALTH_EAT_HEALTH:98.000" ] \
	&& [ "$(get HEALTH_EAT_HUNGER)" != "$green_eat_hunger" ] \
	&& [ "$(get HEALTH_EAT_HEALTH)" != "$green_eat_health" ]; then
	pass "RED: config-only eat edit changes both hunger and health restoration"
else
	fail "eat config edit did not change restoration: '$(get HEALTH_EAT_HUNGER)' '$(get HEALTH_EAT_HEALTH)'"
fi

# GREEN: restore both configs; every observation returns to baseline.
cp "$BACKUP_S" "$SIM"
cp "$BACKUP_V" "$VISUALS"
CURRENT="$(snapshot)"
if [ "$(get HEALTH_STARVE_4S)" = "$green_rate" ] \
	&& [ "$(get HEALTH_BOUNDARY_ABOVE)" = "$green_above" ] \
	&& [ "$(get HEALTH_BOUNDARY_ZERO)" = "$green_zero" ] \
	&& [ "$(get HEALTH_EAT_HUNGER)" = "$green_eat_hunger" ] \
	&& [ "$(get HEALTH_EAT_HEALTH)" = "$green_eat_health" ]; then
	pass "GREEN: restoring the configs restores every observed behavior"
else
	fail "restoring config did not restore behavior: $(get HEALTH_STARVE_4S) $(get HEALTH_BOUNDARY_ABOVE) $(get HEALTH_BOUNDARY_ZERO) $(get HEALTH_EAT_HUNGER) $(get HEALTH_EAT_HEALTH)"
fi

# --- AC5: no survival numbers baked into logic -----------------------------
hardcoded=$(grep -vE '^[[:space:]]*#' "$CORE" "$VIEW" | grep -nE '\b1\.25\b|\b98\.75\b|\b100\b|\b50\.0\b|\b5\.0\b' || true)
if [ -z "$hardcoded" ]; then
	pass "core and view contain no hardcoded health, rate or action numbers"
else
	fail "survival numbers hardcoded in logic: $hardcoded"
fi

# --- AC6: full regression ---------------------------------------------------
"$ROOT/tools/run_tests.sh" >"$TMP/suite.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'All tests passed' "$TMP/suite.log"; then
	pass "headless GUT suite is green"
else
	fail "GUT suite regressed (rc=$rc): $(tail -n 4 "$TMP/suite.log" | tr '\n' ' ')"
fi

for verifier in verify_hunger verify_simulation_core verify_day_night_phase verify_day_night_visual; do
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
