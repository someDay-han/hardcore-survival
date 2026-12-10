#!/usr/bin/env bash
# Ticket 07 acceptance checks. Exercises external behavior only:
#   AC1 - cap 150 and a full hunger bar at game start, all from config
#   AC2 - drain is 9.375/minute and 75 per 480s game day, via tick()
#   AC3 - hunger floors at zero and does NOT damage health (ticket 08)
#   AC4 - the real scene's bar reflects core state and keeps no local timer
#   AC5 - RED->GREEN: config-only edits change cap/rate/bar, restoring returns
#   AC6 - no survival numbers are hardcoded in the core or the view
#   AC7 - the headless GUT suite and the ticket 05/06 verifiers stay green
# Any FAIL makes this script exit non-zero. Nothing is faked or ignored.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
SIM="$ROOT/config/simulation.json"
VISUALS="$ROOT/config/hunger_visuals.json"
CORE="$ROOT/simulation/simulation_core.gd"
VIEW="$ROOT/scripts/day_night_view.gd"
PROBE="res://tools/probe_hunger.gd"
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

probe() {
	"$GODOT" --headless --path "$ROOT" --script "$PROBE" 2>&1 | grep '^HUNGER_'
}
get() {
	probe | grep "^$1:" | head -n 1
}

# --- AC1: cap and full start ------------------------------------------------
if [ "$(get HUNGER_CAP)" = "HUNGER_CAP:150.000" ]; then
	pass "hunger cap is 150, read from config"
else
	fail "cap wrong: '$(get HUNGER_CAP)'"
fi
if [ "$(get HUNGER_INITIAL)" = "HUNGER_INITIAL:150.000" ]; then
	pass "a new state starts with a full 150 hunger"
else
	fail "initial hunger wrong: '$(get HUNGER_INITIAL)'"
fi

# --- AC2: drain rate --------------------------------------------------------
if [ "$(get HUNGER_MINUTE_DRAIN)" = "HUNGER_MINUTE_DRAIN:9.375" ]; then
	pass "one minute drains 9.375 hunger"
else
	fail "minute drain wrong: '$(get HUNGER_MINUTE_DRAIN)'"
fi
if [ "$(get HUNGER_DAY_DRAIN)" = "HUNGER_DAY_DRAIN:75.000" ]; then
	pass "one 480s game day drains exactly 75 hunger"
else
	fail "game-day drain wrong: '$(get HUNGER_DAY_DRAIN)'"
fi
if [ "$(get HUNGER_RATE)" = "HUNGER_RATE:-0.15625" ]; then
	pass "the drain is a single config-driven rate, not a separate clock"
else
	fail "hunger rate wrong: '$(get HUNGER_RATE)'"
fi

# --- AC3: floor and no starvation damage -----------------------------------
if [ "$(get HUNGER_FLOOR)" = "HUNGER_FLOOR:0.000" ] && [ "$(get HUNGER_FLOOR_AGAIN)" = "HUNGER_FLOOR_AGAIN:0.000" ]; then
	pass "hunger floors at zero and never goes negative"
else
	fail "hunger floor wrong: '$(get HUNGER_FLOOR)' '$(get HUNGER_FLOOR_AGAIN)'"
fi
if [ "$(get HUNGER_HEALTH_AT_ZERO)" = "HUNGER_HEALTH_AT_ZERO:0.000" ]; then
	pass "health is untouched at zero hunger (starvation damage belongs to ticket 08)"
else
	fail "health changed at zero hunger: '$(get HUNGER_HEALTH_AT_ZERO)'"
fi

# --- AC4: the bar reflects core state, with no timer of its own -------------
if [ "$(get HUNGER_BAR_VALUE)" = "HUNGER_BAR_VALUE:75.000" ] \
	&& [ "$(get HUNGER_BAR_RATIO)" = "HUNGER_BAR_RATIO:0.50000" ] \
	&& [ "$(get HUNGER_BAR_CAP)" = "HUNGER_BAR_CAP:150.000" ] \
	&& [ "$(get HUNGER_BAR_FILL)" = "HUNGER_BAR_FILL:200.000" ] \
	&& [ "$(get HUNGER_BAR_LABEL)" = "HUNGER_BAR_LABEL:HUNGER 75 / 150" ]; then
	pass "the bar renders the handed-in core state (value, ratio, fill, label)"
else
	fail "bar readout wrong: $(get HUNGER_BAR_VALUE) $(get HUNGER_BAR_RATIO) $(get HUNGER_BAR_CAP) $(get HUNGER_BAR_FILL) $(get HUNGER_BAR_LABEL)"
fi
bar_steps="$(get HUNGER_BAR_AFTER_STEPS | cut -d: -f2)"
expected_steps="$(get HUNGER_BAR_EXPECTED_STEPS | cut -d: -f2)"
if [ -n "$bar_steps" ] && [ "$bar_steps" = "$expected_steps" ]; then
	pass "the bar tracks an independent core tick-for-tick (no local countdown)"
else
	fail "bar diverged from the core: '$bar_steps' vs '$expected_steps'"
fi

# --- AC5: RED -> GREEN by editing config only -------------------------------
green_day="$(get HUNGER_DAY_DRAIN)"
green_cap="$(get HUNGER_CAP)"
green_fill="$(get HUNGER_BAR_FILL)"
green_label="$(get HUNGER_BAR_LABEL)"

# RED 1: change the drain rate; consumption must change.
sed -i 's/"per_second": -0.15625/"per_second": -0.1/' "$SIM"
red_day="$(get HUNGER_DAY_DRAIN)"
if [ "$red_day" = "HUNGER_DAY_DRAIN:48.000" ] && [ "$red_day" != "$green_day" ]; then
	pass "RED: config-only rate edit changes the drain (75 -> 48 per day)"
else
	fail "rate config edit did not change drain: '$red_day'"
fi

# RED 2: change the cap (and the full starting value); cap and label must move.
cp "$BACKUP_S" "$SIM"
sed -i 's/"max": 150.0, "when_present": true/"max": 200.0, "when_present": true/' "$SIM"
sed -i 's/"hunger": 150.0,/"hunger": 200.0,/' "$SIM"
red_cap="$(get HUNGER_CAP)"
red_label="$(get HUNGER_BAR_LABEL)"
if [ "$red_cap" = "HUNGER_CAP:200.000" ] && [ "$red_cap" != "$green_cap" ] \
	&& [ "$red_label" = "HUNGER_BAR_LABEL:HUNGER 100 / 200" ] && [ "$red_label" != "$green_label" ]; then
	pass "RED: config-only cap edit changes the cap and the bar label"
else
	fail "cap config edit did not change cap/label: '$red_cap' '$red_label'"
fi

# RED 3: change the bar width; the same state renders a different fill.
cp "$BACKUP_S" "$SIM"
sed -i 's/"full_width": 400.0/"full_width": 300.0/' "$VISUALS"
red_fill="$(get HUNGER_BAR_FILL)"
if [ "$red_fill" = "HUNGER_BAR_FILL:150.000" ] && [ "$red_fill" != "$green_fill" ]; then
	pass "RED: config-only width edit changes the bar fill (200 -> 150)"
else
	fail "width config edit did not change the fill: '$red_fill'"
fi

# GREEN: restore both configs; every observation returns to baseline.
cp "$BACKUP_S" "$SIM"
cp "$BACKUP_V" "$VISUALS"
green_cap2="$(get HUNGER_CAP)"
green_day2="$(get HUNGER_DAY_DRAIN)"
green_fill2="$(get HUNGER_BAR_FILL)"
green_label2="$(get HUNGER_BAR_LABEL)"
if [ "$green_cap2" = "$green_cap" ] && [ "$green_day2" = "$green_day" ] \
	&& [ "$green_fill2" = "$green_fill" ] && [ "$green_label2" = "$green_label" ]; then
	pass "GREEN: restoring the configs restores cap, drain and bar rendering"
else
	fail "restoring config did not restore behavior: '$green_cap2' '$green_day2' '$green_fill2' '$green_label2'"
fi

# --- AC6: no survival numbers baked into logic ------------------------------
hardcoded=$(grep -vE '^[[:space:]]*#' "$CORE" "$VIEW" | grep -nE '\b150\b|\b75\b|0\.15625|9\.375' || true)
if [ -z "$hardcoded" ]; then
	pass "core and view contain no hardcoded cap or drain numbers"
else
	fail "survival numbers hardcoded in logic: $hardcoded"
fi

# --- AC7: full regression ---------------------------------------------------
"$ROOT/tools/run_tests.sh" >"$TMP/suite.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'All tests passed' "$TMP/suite.log"; then
	pass "headless GUT suite is green"
else
	fail "GUT suite regressed (rc=$rc): $(tail -n 4 "$TMP/suite.log" | tr '\n' ' ')"
fi

for verifier in verify_day_night_visual verify_day_night_phase verify_simulation_core verify_skeleton; do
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
