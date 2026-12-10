#!/usr/bin/env bash
# Ticket 06 acceptance checks. Observes only headless node state through the
# real scene -- no display, GPU or pixel inspection, nothing faked.
#   AC1 - the scene's visible phase sequence equals the core's 16-step day
#   AC2 - each phase paints a distinct background color and label
#   AC3 - the night boundary matches the core/config, with no local timer
#   AC4 - RED->GREEN: config-only edits move the look and the boundary;
#         restoring the config restores both (no scene-code edit)
#   AC5 - cadence numbers are not hardcoded in the scene
#   AC6 - the headless GUT suite is green
#   AC7 - ticket 01's headless main-scene verifier is still green
# Any FAIL makes this script exit non-zero.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
VISUALS="$ROOT/config/day_night_visuals.json"
SIM="$ROOT/config/simulation.json"
SCENE="$ROOT/scripts/day_night_view.gd"
PROBE="res://tools/probe_day_night_visual.gd"
BACKUP_V="$(mktemp)"
BACKUP_S="$(mktemp)"
TMP="$(mktemp -d)"
trap 'cp "$BACKUP_V" "$VISUALS" 2>/dev/null; cp "$BACKUP_S" "$SIM" 2>/dev/null; rm -rf "$TMP" "$BACKUP_V" "$BACKUP_S"' EXIT
cp "$VISUALS" "$BACKUP_V"
cp "$SIM" "$BACKUP_S"

failures=0
pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1" >&2; failures=$((failures + 1)); }

if [ ! -x "$GODOT" ]; then
	echo "FATAL: Godot binary not executable: $GODOT" >&2
	exit 2
fi

probe() {
	"$GODOT" --headless --path "$ROOT" --script "$PROBE" 2>&1 | grep '^VISUAL_'
}
get() {
	probe | grep "^$1:" | head -n 1
}
mapping_lines() {
	probe | grep -E '^VISUAL_(day|dusk|night):'
}
field_of() {
	mapping_lines | grep "^VISUAL_$1:" | cut -d: -f2 | cut -d'|' -f"$2"
}

EXPECTED_ORDER='day,day,day,day,day,day,day,dusk,dusk,dusk,dusk,night,night,night,night,day'

# --- AC1: the scene follows the core's full day ---------------------------
order="$(get VISUAL_ORDER)"
if [ "$order" = "VISUAL_ORDER:$EXPECTED_ORDER" ]; then
	pass "scene phase sequence equals the core's 16-step day"
else
	fail "scene visual sequence wrong: '$order'"
fi

# --- AC2: every phase has its own visible look ----------------------------
count="$(mapping_lines | wc -l)"
if [ "$count" -eq 3 ]; then
	pass "all three core phases have a visual mapping"
else
	fail "expected 3 phase mappings, saw $count"
fi

colors="$(mapping_lines | cut -d: -f2 | cut -d'|' -f1 | sort -u | wc -l)"
labels="$(mapping_lines | cut -d: -f2 | cut -d'|' -f2 | sort -u | wc -l)"
if [ "$colors" -eq 3 ]; then
	pass "each phase paints a distinct background color"
else
	fail "background colors are not distinct (unique=$colors)"
fi
if [ "$labels" -eq 3 ]; then
	pass "each phase paints a distinct label"
else
	fail "phase labels are not distinct (unique=$labels)"
fi

# --- AC3: night begins where the core says it does ------------------------
night_segment="$(get VISUAL_NIGHT_SEGMENT)"
if [ "$night_segment" = "VISUAL_NIGHT_SEGMENT:12" ]; then
	pass "night begins at the core's segment 12 (no local timer)"
else
	fail "night boundary wrong: '$night_segment'"
fi

# --- AC4: RED -> GREEN through config only --------------------------------
day_color_before="$(field_of day 1)"
sed -i 's/"color": \[0.53, 0.81, 0.92, 1.0\]/"color": [0.11, 0.22, 0.33, 1.0]/' "$VISUALS"
day_color_red="$(field_of day 1)"
if [ -n "$day_color_before" ] && [ -n "$day_color_red" ] && [ "$day_color_red" != "$day_color_before" ]; then
	pass "RED: changing visuals config repaints the day background ($day_color_before -> $day_color_red)"
else
	fail "visuals config edit did not repaint the scene ('$day_color_before' -> '$day_color_red')"
fi

cp "$BACKUP_V" "$VISUALS"
day_color_green="$(field_of day 1)"
if [ "$day_color_green" = "$day_color_before" ]; then
	pass "GREEN: restoring visuals config restores the original background"
else
	fail "restoring visuals config did not restore the color: '$day_color_green'"
fi

# A config-only cadence change must move the visible night boundary too.
sed -i 's/"name": "day", "segments": 8/"name": "day", "segments": 6/' "$SIM"
sed -i 's/"name": "night", "segments": 4/"name": "night", "segments": 6/' "$SIM"
night_red="$(get VISUAL_NIGHT_SEGMENT)"
if [ "$night_red" = "VISUAL_NIGHT_SEGMENT:10" ]; then
	pass "RED: config-only phase proportions move the visible night boundary to segment 10"
else
	fail "cadence config change did not move the visible boundary: '$night_red'"
fi

cp "$BACKUP_S" "$SIM"
night_green="$(get VISUAL_NIGHT_SEGMENT)"
if [ "$night_green" = "VISUAL_NIGHT_SEGMENT:12" ]; then
	pass "GREEN: restoring cadence config restores the night boundary"
else
	fail "restoring cadence config did not restore the boundary: '$night_green'"
fi

# --- AC5: no timing numbers in the scene ---------------------------------
hardcoded=$(grep -vE '^[[:space:]]*#' "$SCENE" | grep -nE '\b480\b|\b240\b|30\.0|\b16\b|Timer' || true)
if [ -z "$hardcoded" ]; then
	pass "scene contains no hardcoded day length, segment cadence or Timer"
else
	fail "scene hardcodes timing: $hardcoded"
fi

# --- AC6: full suite ------------------------------------------------------
"$ROOT/tools/run_tests.sh" >"$TMP/suite.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'All tests passed' "$TMP/suite.log"; then
	pass "headless GUT suite is green"
else
	fail "GUT suite regressed (rc=$rc): $(tail -n 4 "$TMP/suite.log" | tr '\n' ' ')"
fi

# --- AC7: main scene still runs headlessly --------------------------------
"$ROOT/tools/verify_skeleton.sh" >"$TMP/skeleton.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && ! grep -q '^FAIL' "$TMP/skeleton.log"; then
	pass "ticket 01 main-scene verifier still passes"
else
	fail "ticket 01 verifier regressed (rc=$rc): $(tail -n 4 "$TMP/skeleton.log" | tr '\n' ' ')"
fi

printf '\nsummary: failures=%d\n' "$failures"
exit "$failures"
