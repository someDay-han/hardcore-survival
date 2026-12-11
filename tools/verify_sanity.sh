#!/usr/bin/env bash
# Ticket 09 acceptance checks. Exercises external behavior only:
#   AC1 - full sanity from config and the verified -5/min at dusk OR near light,
#         with no double drain when both gates are present
#   AC2 - sanity floors at the configured minimum and tick never mutates input
#   AC3 - the real scene's sanity bar reflects core state, light is an input
#   AC4 - RED->GREEN: config-only edits change the rate, both gates, the bar
#         width, and restoring the configs returns every observation
#   AC5 - no survival numbers are hardcoded in the core or the view
#   AC6 - the headless GUT suite and every existing verifier stay green
# Any FAIL makes this script exit non-zero. Nothing is faked or ignored.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
SIM="$ROOT/config/simulation.json"
VISUALS="$ROOT/config/sanity_visuals.json"
CORE="$ROOT/simulation/simulation_core.gd"
VIEW="$ROOT/scripts/day_night_view.gd"
PROBE="res://tools/probe_sanity.gd"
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
	"$GODOT" --headless --path "$ROOT" --script "$PROBE" 2>&1 | grep '^SANITY_'
}
snapshot_light() {
	"$GODOT" --headless --path "$ROOT" --script "res://tools/probe_light_input.gd" 2>&1 | grep '^LIGHT_INPUT_'
}
CURRENT="$(snapshot)"
if ! printf '%s\n' "$CURRENT" | grep -q '^SANITY_INITIAL:'; then
	echo "FATAL: sanity probe produced no observations" >&2
	exit 2
fi
get() { printf '%s\n' "$CURRENT" | grep "^$1:" | head -n 1; }

# --- AC1: full sanity and the verified conditional rate --------------------
if [ "$(get SANITY_INITIAL)" = "SANITY_INITIAL:100.000" ] \
	&& [ "$(get SANITY_CAP)" = "SANITY_CAP:100.000" ] \
	&& [ "$(get SANITY_RATE_PER_MIN)" = "SANITY_RATE_PER_MIN:-5.00000" ]; then
	pass "sanity starts full, cap and -5/min rate come from config"
else
	fail "initial/cap/rate wrong: '$(get SANITY_INITIAL)' '$(get SANITY_CAP)' '$(get SANITY_RATE_PER_MIN)'"
fi
if [ "$(get SANITY_DUSK_60S)" = "SANITY_DUSK_60S:95.000" ] \
	&& [ "$(get SANITY_DUSK_120S)" = "SANITY_DUSK_120S:90.000" ] \
	&& [ "$(get SANITY_LIGHT_60S)" = "SANITY_LIGHT_60S:95.000" ]; then
	pass "dusk and near light each drain exactly 5 sanity per minute"
else
	fail "conditional rate wrong: '$(get SANITY_DUSK_60S)' '$(get SANITY_DUSK_120S)' '$(get SANITY_LIGHT_60S)'"
fi
# An unlit day takes no slow drain (100). An unlit night now takes ticket 10's
# distinct -50/min total-darkness rule (50), not the slow -5/min rule.
if [ "$(get SANITY_DAY_DARK_60S)" = "SANITY_DAY_DARK_60S:100.000" ] \
	&& [ "$(get SANITY_NIGHT_60S)" = "SANITY_NIGHT_60S:50.000" ]; then
	pass "unlit day takes no slow drain; unlit night takes ticket 10's -50/min instead"
else
	fail "non-gated phases drained: '$(get SANITY_DAY_DARK_60S)' '$(get SANITY_NIGHT_60S)'"
fi
if [ "$(get SANITY_BOTH_60S)" = "SANITY_BOTH_60S:95.000" ]; then
	pass "dusk OR light is one gate, not two stacked drains"
else
	fail "dusk and light stacked incorrectly: '$(get SANITY_BOTH_60S)'"
fi

# --- AC2: floor and purity --------------------------------------------------
if [ "$(get SANITY_FLOOR)" = "SANITY_FLOOR:0.000" ] \
	&& [ "$(get SANITY_CALLER)" = "SANITY_CALLER:2.000" ]; then
	pass "sanity floors at zero and tick leaves the caller state untouched"
else
	fail "floor/purity wrong: '$(get SANITY_FLOOR)' '$(get SANITY_CALLER)'"
fi

# --- AC3: the bar renders core state; light is an input ---------------------
if [ "$(get SANITY_BAR_VALUE)" = "SANITY_BAR_VALUE:50.000" ] \
	&& [ "$(get SANITY_BAR_RATIO)" = "SANITY_BAR_RATIO:0.50000" ] \
	&& [ "$(get SANITY_BAR_CAP)" = "SANITY_BAR_CAP:100.000" ] \
	&& [ "$(get SANITY_BAR_FILL)" = "SANITY_BAR_FILL:200.000" ] \
	&& [ "$(get SANITY_BAR_LABEL)" = "SANITY_BAR_LABEL:SANITY 50 / 100" ]; then
	pass "the bar renders the handed-in core state (value, ratio, fill, label)"
else
	fail "bar readout wrong: $(get SANITY_BAR_VALUE) $(get SANITY_BAR_RATIO) $(get SANITY_BAR_CAP) $(get SANITY_BAR_FILL) $(get SANITY_BAR_LABEL)"
fi
if [ "$(get SANITY_UNLIT_INPUT_60S)" = "SANITY_UNLIT_INPUT_60S:100.000" ] \
	&& [ "$(get SANITY_LIGHT_INPUT_60S)" = "SANITY_LIGHT_INPUT_60S:95.000" ]; then
	pass "light is supplied as input; the core alone applies the drain"
else
	fail "light input seam wrong: '$(get SANITY_UNLIT_INPUT_60S)' '$(get SANITY_LIGHT_INPUT_60S)'"
fi
LIGHT_CURRENT="$(snapshot_light)"
lightget() { printf '%s\n' "$LIGHT_CURRENT" | grep "^$1:" | head -n 1; }
if [ "$(lightget LIGHT_INPUT_ACTION)" = "LIGHT_INPUT_ACTION:1" ] \
	&& [ "$(lightget LIGHT_INPUT_INITIAL)" = "LIGHT_INPUT_INITIAL:0" ] \
	&& [ "$(lightget LIGHT_INPUT_ON)" = "LIGHT_INPUT_ON:1" ] \
	&& [ "$(lightget LIGHT_INPUT_ON_DISTANCE)" = "LIGHT_INPUT_ON_DISTANCE:0.000" ] \
	&& [ "$(lightget LIGHT_INPUT_OFF)" = "LIGHT_INPUT_OFF:0" ]; then
	pass "a real player input action toggles the numeric light state"
else
	fail "player light input wiring wrong: $LIGHT_CURRENT"
fi

# --- AC4: RED -> GREEN by editing config only -------------------------------
green_dusk="$(get SANITY_DUSK_60S)"
green_night="$(get SANITY_NIGHT_60S)"
green_light="$(get SANITY_LIGHT_60S)"
green_dark="$(get SANITY_DAY_DARK_60S)"
green_fill="$(get SANITY_BAR_FILL)"

# RED 1: change only the rate; the same dusk minute drains twice as fast.
sed -i 's/-0\.08333333333333333/-0.16666666666666666/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get SANITY_DUSK_60S)" = "SANITY_DUSK_60S:90.000" ] \
	&& [ "$(get SANITY_RATE_PER_MIN)" = "SANITY_RATE_PER_MIN:-10.00000" ] \
	&& [ "$(get SANITY_DUSK_60S)" != "$green_dusk" ]; then
	pass "RED: config-only rate edit doubles the dusk drain (5 -> 10 per minute)"
else
	fail "rate config edit did not change the drain: '$(get SANITY_DUSK_60S)' '$(get SANITY_RATE_PER_MIN)'"
fi

# RED 2: change only the phase gate; dusk stops and the configured phase starts.
cp "$BACKUP_S" "$SIM"
sed -i 's/"value": "dusk"/"value": "night"/' "$SIM"
CURRENT="$(snapshot)"
# With the slow rule re-gated to night, a dark night now takes both the slow
# -5/min and ticket 10's -50/min, so 100 - 5 - 50 = 45 (was 95 before t10).
if [ "$(get SANITY_DUSK_60S)" = "SANITY_DUSK_60S:100.000" ] \
	&& [ "$(get SANITY_NIGHT_60S)" = "SANITY_NIGHT_60S:45.000" ] \
	&& [ "$(get SANITY_DUSK_60S)" != "$green_dusk" ] \
	&& [ "$(get SANITY_NIGHT_60S)" != "$green_night" ]; then
	pass "RED: config-only phase gate edit moves the slow drain to another phase"
else
	fail "phase gate config edit did not move the drain: '$(get SANITY_DUSK_60S)' '$(get SANITY_NIGHT_60S)'"
fi

# RED 3: change only the light gate; near light stops and unlit day starts.
cp "$BACKUP_S" "$SIM"
sed -i '/"field": "near_light"/s/"value": 1.0/"value": 0.0/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get SANITY_LIGHT_60S)" = "SANITY_LIGHT_60S:100.000" ] \
	&& [ "$(get SANITY_DAY_DARK_60S)" = "SANITY_DAY_DARK_60S:95.000" ] \
	&& [ "$(get SANITY_LIGHT_60S)" != "$green_light" ] \
	&& [ "$(get SANITY_DAY_DARK_60S)" != "$green_dark" ]; then
	pass "RED: config-only light gate edit moves the drain to unlit conditions"
else
	fail "light gate config edit did not move the drain: '$(get SANITY_LIGHT_60S)' '$(get SANITY_DAY_DARK_60S)'"
fi

# RED 4: change only the bar width; the fill follows the visuals config.
cp "$BACKUP_V" "$VISUALS"
sed -i 's/"full_width": 400.0/"full_width": 300.0/' "$VISUALS"
CURRENT="$(snapshot)"
if [ "$(get SANITY_BAR_FILL)" = "SANITY_BAR_FILL:150.000" ] \
	&& [ "$(get SANITY_BAR_FILL)" != "$green_fill" ]; then
	pass "RED: config-only visuals edit resizes the bar without a view edit"
else
	fail "visual config edit did not resize the bar: '$(get SANITY_BAR_FILL)'"
fi

# GREEN: restore both configs; every observation returns to baseline.
cp "$BACKUP_S" "$SIM"
cp "$BACKUP_V" "$VISUALS"
CURRENT="$(snapshot)"
if [ "$(get SANITY_DUSK_60S)" = "$green_dusk" ] \
	&& [ "$(get SANITY_NIGHT_60S)" = "$green_night" ] \
	&& [ "$(get SANITY_LIGHT_60S)" = "$green_light" ] \
	&& [ "$(get SANITY_DAY_DARK_60S)" = "$green_dark" ] \
	&& [ "$(get SANITY_BAR_FILL)" = "$green_fill" ]; then
	pass "GREEN: restoring the configs restores every observed behavior"
else
	fail "restoring config did not restore behavior: $(get SANITY_DUSK_60S) $(get SANITY_NIGHT_60S) $(get SANITY_LIGHT_60S) $(get SANITY_DAY_DARK_60S) $(get SANITY_BAR_FILL)"
fi

# --- AC5: no survival numbers baked into logic ------------------------------
hardcoded=$(grep -vE '^[[:space:]]*#' "$CORE" "$VIEW" | grep -nE '\b100\b|\b95\b|\b90\b|\b5\.0\b|0\.0833|0\.1666' || true)
if [ -z "$hardcoded" ]; then
	pass "core and view contain no hardcoded sanity, rate or bar numbers"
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

for verifier in "$ROOT"/tools/verify_*.sh; do
	name="$(basename "$verifier" .sh)"
	if [ "$name" = "verify_sanity" ]; then
		continue
	fi
	"$verifier" >"$TMP/$name.log" 2>&1
	rc=$?
	if [ "$rc" -eq 0 ] && ! grep -q '^FAIL' "$TMP/$name.log"; then
		pass "$name still green"
	else
		fail "$name regressed (rc=$rc): $(tail -n 4 "$TMP/$name.log" | tr '\n' ' ')"
	fi
done

printf '\nsummary: failures=%d\n' "$failures"
exit "$failures"
