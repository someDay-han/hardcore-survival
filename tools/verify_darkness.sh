#!/usr/bin/env bash
# Ticket 10 acceptance checks. Exercises external behavior only, through the
# single tick(state, delta) seam:
#   AC1 - the verified -50/min sanity rate in total darkness (night AND no
#         light), with the floor and no double-apply of the slow -5/min rule
#   AC2 - the Charlie damage event fires only in total darkness
#   AC3 - that event costs configured health; getting light stops the cost
#   AC4 - floor and purity (tick leaves the caller state untouched)
#   AC5 - RED->GREEN: config-only edits change the rate, both gates, the
#         Charlie gate and the damage; restoring the config restores behavior
#   AC6 - no survival numbers are hardcoded in the core or the view
#   AC7 - the headless GUT suite stays green
# Any FAIL makes this script exit non-zero. Nothing is faked or ignored.
# Other verifiers are intentionally not re-run here: every existing verifier
# already loops over all verify_*.sh scripts, so re-running them from here
# would recurse. Full cross-verifier regression is checked by run_tests.sh and
# by running each verifier directly.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
SIM="$ROOT/config/simulation.json"
CORE="$ROOT/simulation/simulation_core.gd"
VIEW="$ROOT/scripts/day_night_view.gd"
PROBE="res://tools/probe_darkness.gd"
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
	"$GODOT" --headless --path "$ROOT" --script "$PROBE" 2>&1 | grep '^DARKNESS_'
}
CURRENT="$(snapshot)"
if ! printf '%s\n' "$CURRENT" | grep -q '^DARKNESS_RATE_PER_MIN:'; then
	echo "FATAL: darkness probe produced no observations" >&2
	exit 2
fi
get() { printf '%s\n' "$CURRENT" | grep "^$1:" | head -n 1; }

# --- AC1: verified rate, no double-apply -----------------------------------
if [ "$(get DARKNESS_RATE_PER_MIN)" = "DARKNESS_RATE_PER_MIN:-50.00000" ] \
	&& [ "$(get DARKNESS_DAMAGE_PER_MIN)" = "DARKNESS_DAMAGE_PER_MIN:-15.00000" ]; then
	pass "rate and damage come from config (-50 sanity/min, -15 health/min)"
else
	fail "config rates wrong: '$(get DARKNESS_RATE_PER_MIN)' '$(get DARKNESS_DAMAGE_PER_MIN)'"
fi
if [ "$(get DARKNESS_NIGHT_60S)" = "DARKNESS_NIGHT_60S:50.000" ] \
	&& [ "$(get DARKNESS_NIGHT_120S)" = "DARKNESS_NIGHT_120S:0.000" ]; then
	pass "a dark night drains exactly 50 sanity per minute and floors at zero"
else
	fail "darkness rate wrong: '$(get DARKNESS_NIGHT_60S)' '$(get DARKNESS_NIGHT_120S)'"
fi
if [ "$(get DARKNESS_NIGHT_LIGHT_60S)" = "DARKNESS_NIGHT_LIGHT_60S:95.000" ] \
	&& [ "$(get DARKNESS_DUSK_60S)" = "DARKNESS_DUSK_60S:95.000" ] \
	&& [ "$(get DARKNESS_DAY_DARK_60S)" = "DARKNESS_DAY_DARK_60S:100.000" ]; then
	pass "the slow -5/min rule stays intact and never stacks into -55/min"
else
	fail "slow rule or gating wrong: '$(get DARKNESS_NIGHT_LIGHT_60S)' '$(get DARKNESS_DUSK_60S)' '$(get DARKNESS_DAY_DARK_60S)'"
fi

# --- AC2: Charlie event only in total darkness -----------------------------
if [ "$(get DARKNESS_CHARLIE_NIGHT)" = "DARKNESS_CHARLIE_NIGHT:1" ] \
	&& [ "$(get DARKNESS_CHARLIE_NIGHT_LIGHT)" = "DARKNESS_CHARLIE_NIGHT_LIGHT:0" ] \
	&& [ "$(get DARKNESS_CHARLIE_DUSK)" = "DARKNESS_CHARLIE_DUSK:0" ] \
	&& [ "$(get DARKNESS_CHARLIE_DAY)" = "DARKNESS_CHARLIE_DAY:0" ]; then
	pass "Charlie damage event fires only for night AND no light"
else
	fail "Charlie event gate wrong: '$(get DARKNESS_CHARLIE_NIGHT)' '$(get DARKNESS_CHARLIE_NIGHT_LIGHT)' '$(get DARKNESS_CHARLIE_DUSK)' '$(get DARKNESS_CHARLIE_DAY)'"
fi

# --- AC3: real health cost, stopped by light -------------------------------
if [ "$(get DARKNESS_HEALTH_NIGHT_60S)" = "DARKNESS_HEALTH_NIGHT_60S:85.000" ] \
	&& [ "$(get DARKNESS_HEALTH_NIGHT_LIGHT_60S)" = "DARKNESS_HEALTH_NIGHT_LIGHT_60S:100.000" ]; then
	pass "darkness costs configured health; holding a light prevents it"
else
	fail "Charlie health cost wrong: '$(get DARKNESS_HEALTH_NIGHT_60S)' '$(get DARKNESS_HEALTH_NIGHT_LIGHT_60S)'"
fi

# --- AC4: floor and purity --------------------------------------------------
if [ "$(get DARKNESS_FLOOR)" = "DARKNESS_FLOOR:0.000" ] \
	&& [ "$(get DARKNESS_CALLER)" = "DARKNESS_CALLER:2.000" ]; then
	pass "darkness sanity floors at zero and tick leaves the caller untouched"
else
	fail "floor/purity wrong: '$(get DARKNESS_FLOOR)' '$(get DARKNESS_CALLER)'"
fi

# --- AC5: RED -> GREEN by editing config only ------------------------------
green_rate="$(get DARKNESS_RATE_PER_MIN)"
green_night="$(get DARKNESS_NIGHT_60S)"
green_night_light="$(get DARKNESS_NIGHT_LIGHT_60S)"
green_charlie_night="$(get DARKNESS_CHARLIE_NIGHT)"
green_charlie_light="$(get DARKNESS_CHARLIE_NIGHT_LIGHT)"
green_health="$(get DARKNESS_HEALTH_NIGHT_60S)"

# RED 1: change only the -50 rate; the same dark minute costs half as much.
sed -i 's/-0\.8333333333333334/-0.4166666666666667/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get DARKNESS_RATE_PER_MIN)" = "DARKNESS_RATE_PER_MIN:-25.00000" ] \
	&& [ "$(get DARKNESS_NIGHT_60S)" = "DARKNESS_NIGHT_60S:75.000" ] \
	&& [ "$(get DARKNESS_NIGHT_60S)" != "$green_night" ]; then
	pass "RED: config-only rate edit halves the dark-minute drain (50 -> 25)"
else
	fail "rate config edit did not change behavior: '$(get DARKNESS_RATE_PER_MIN)' '$(get DARKNESS_NIGHT_60S)'"
fi

# RED 2: change only the derived darkness phase gate; night stops, day starts.
cp "$BACKUP" "$SIM"
sed -i '/"field": "in_darkness"/,/"value_when_true"/ s/"value": "night"/"value": "day"/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get DARKNESS_NIGHT_60S)" = "DARKNESS_NIGHT_60S:100.000" ] \
	&& [ "$(get DARKNESS_DAY_DARK_60S)" = "DARKNESS_DAY_DARK_60S:50.000" ] \
	&& [ "$(get DARKNESS_CHARLIE_NIGHT)" = "DARKNESS_CHARLIE_NIGHT:0" ] \
	&& [ "$(get DARKNESS_NIGHT_60S)" != "$green_night" ]; then
	pass "RED: config-only phase-gate edit moves both darkness effects to another phase"
else
	fail "phase gate edit did not move behavior: '$(get DARKNESS_NIGHT_60S)' '$(get DARKNESS_DAY_DARK_60S)' '$(get DARKNESS_CHARLIE_NIGHT)'"
fi

# RED 3: change only the derived near-light gate; holding light no longer stops either effect.
cp "$BACKUP" "$SIM"
sed -i '/"field": "in_darkness"/,/"value_when_true"/ s/"op": "equals", "value": 0\.0/"op": "equals", "value": 1.0/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get DARKNESS_NIGHT_60S)" = "DARKNESS_NIGHT_60S:100.000" ] \
	&& [ "$(get DARKNESS_NIGHT_LIGHT_60S)" = "DARKNESS_NIGHT_LIGHT_60S:45.000" ] \
	&& [ "$(get DARKNESS_CHARLIE_NIGHT)" = "DARKNESS_CHARLIE_NIGHT:0" ] \
	&& [ "$(get DARKNESS_CHARLIE_NIGHT_LIGHT)" = "DARKNESS_CHARLIE_NIGHT_LIGHT:1" ] \
	&& [ "$(get DARKNESS_NIGHT_LIGHT_60S)" != "$green_night_light" ]; then
	pass "RED: config-only light-gate edit moves both effects to the lit condition"
else
	fail "light gate edit did not move behavior: '$(get DARKNESS_NIGHT_60S)' '$(get DARKNESS_NIGHT_LIGHT_60S)' '$(get DARKNESS_CHARLIE_NIGHT_LIGHT)'"
fi

# RED 4: change only the damage rate; the health cost follows the config.
cp "$BACKUP" "$SIM"
sed -i 's/"per_second": -0\.25/"per_second": -0.5/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get DARKNESS_DAMAGE_PER_MIN)" = "DARKNESS_DAMAGE_PER_MIN:-30.00000" ] \
	&& [ "$(get DARKNESS_HEALTH_NIGHT_60S)" = "DARKNESS_HEALTH_NIGHT_60S:70.000" ] \
	&& [ "$(get DARKNESS_HEALTH_NIGHT_60S)" != "$green_health" ]; then
	pass "RED: config-only damage edit doubles the dark-minute health cost (15 -> 30)"
else
	fail "damage config edit did not change health cost: '$(get DARKNESS_DAMAGE_PER_MIN)' '$(get DARKNESS_HEALTH_NIGHT_60S)'"
fi

# GREEN: restore the config; every observation returns to baseline.
cp "$BACKUP" "$SIM"
CURRENT="$(snapshot)"
if [ "$(get DARKNESS_RATE_PER_MIN)" = "$green_rate" ] \
	&& [ "$(get DARKNESS_NIGHT_60S)" = "$green_night" ] \
	&& [ "$(get DARKNESS_NIGHT_LIGHT_60S)" = "$green_night_light" ] \
	&& [ "$(get DARKNESS_CHARLIE_NIGHT)" = "$green_charlie_night" ] \
	&& [ "$(get DARKNESS_CHARLIE_NIGHT_LIGHT)" = "$green_charlie_light" ] \
	&& [ "$(get DARKNESS_HEALTH_NIGHT_60S)" = "$green_health" ]; then
	pass "GREEN: restoring the config restores every observed behavior"
else
	fail "restoring config did not restore behavior: $(get DARKNESS_RATE_PER_MIN) $(get DARKNESS_NIGHT_60S) $(get DARKNESS_CHARLIE_NIGHT) $(get DARKNESS_HEALTH_NIGHT_60S)"
fi

# --- AC6: no survival numbers baked into logic -----------------------------
hardcoded=$(grep -vE '^[[:space:]]*#' "$CORE" "$VIEW" | grep -nE '\b50\b|0\.8333|0\.4166|0\.25\b|\b15\b|\b85\b|\b45\b|\b75\b|\b70\b' || true)
if [ -z "$hardcoded" ]; then
	pass "core and view contain no hardcoded darkness or damage numbers"
else
	fail "survival numbers hardcoded in logic: $hardcoded"
fi

# --- AC7: full GUT regression ----------------------------------------------
"$ROOT/tools/run_tests.sh" >"$TMP/suite.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'All tests passed' "$TMP/suite.log"; then
	pass "headless GUT suite is green"
else
	fail "GUT suite regressed (rc=$rc): $(tail -n 4 "$TMP/suite.log" | tr '\n' ' ')"
fi

printf '\nsummary: failures=%d\n' "$failures"
exit "$failures"
