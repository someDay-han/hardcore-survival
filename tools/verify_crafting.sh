#!/usr/bin/env bash
# Ticket 15 acceptance checks. Exercises external behavior only:
#   AC1 - recipe/build identity and amounts come from the shared config
#   AC2 - craft consumes material and creates a product at the one action seam
#   AC3 - build consumes the crafted item and adds a structure to world state;
#         unaffordable recipes are atomic no-ops, caller state is untouched
#   AC4 - the whole gather->craft->build loop uses one clock/value authority
#   AC5 - RED->GREEN: config-only edits change craft/build outcomes; restoring
#         the config returns every observation
#   AC6 - no recipe numbers or resource/structure names are baked into logic,
#         and the view neither owns nor mutates world state
#   AC7 - the headless GUT suite and every existing verifier stay green
# Any FAIL makes this script exit non-zero. Nothing is faked or ignored.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
SIM="$ROOT/config/simulation.json"
CORE="$ROOT/simulation/simulation_core.gd"
VIEW="$ROOT/scripts/day_night_view.gd"
PROBE="res://tools/probe_crafting.gd"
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
	"$GODOT" --headless --path "$ROOT" --script "$PROBE" 2>&1 \
		| grep -E '^(CRAFT|BUILD|LOOP|SHORT|WIPE|CALLER)_'
}
CURRENT="$(snapshot)"
if ! printf '%s\n' "$CURRENT" | grep -q '^CRAFT_NEED_FIELD:'; then
	echo "FATAL: crafting probe produced no observations" >&2
	exit 2
fi
get() { printf '%s\n' "$CURRENT" | grep "^$1:" | head -n 1; }

# --- AC1: config-sourced recipe and build identity --------------------------
if [ "$(get CRAFT_NEED_FIELD)" = "CRAFT_NEED_FIELD:inventory" ] \
	&& [ "$(get CRAFT_NEED_KEY)" = "CRAFT_NEED_KEY:wood" ] \
	&& [ "$(get CRAFT_NEED_AMOUNT)" = "CRAFT_NEED_AMOUNT:2.00000" ] \
	&& [ "$(get CRAFT_ADD_KEY)" = "CRAFT_ADD_KEY:board" ] \
	&& [ "$(get CRAFT_ADD_AMOUNT)" = "CRAFT_ADD_AMOUNT:1.00000" ] \
	&& [ "$(get CRAFT_EVENT)" = "CRAFT_EVENT:crafted" ] \
	&& [ "$(get BUILD_NEED_KEY)" = "BUILD_NEED_KEY:board" ] \
	&& [ "$(get BUILD_NEED_AMOUNT)" = "BUILD_NEED_AMOUNT:1.00000" ] \
	&& [ "$(get BUILD_APPEND_FIELD)" = "BUILD_APPEND_FIELD:structures" ] \
	&& [ "$(get BUILD_STRUCT_CONFIGURED)" = "BUILD_STRUCT_CONFIGURED:campfire" ] \
	&& [ "$(get BUILD_EVENT)" = "BUILD_EVENT:built" ]; then
	pass "recipe and build identity all come from the shared config"
else
	fail "config-sourced identity wrong: $(get CRAFT_NEED_FIELD) $(get CRAFT_NEED_KEY) $(get CRAFT_NEED_AMOUNT) $(get CRAFT_ADD_KEY) $(get BUILD_STRUCT_CONFIGURED)"
fi

# --- AC2: material consumption and product creation ------------------------
if [ "$(get CRAFT_ONCE_WOOD)" = "CRAFT_ONCE_WOOD:0.000" ] \
	&& [ "$(get CRAFT_ONCE_PRODUCT)" = "CRAFT_ONCE_PRODUCT:1.000" ] \
	&& [ "$(get CRAFT_TWICE_WOOD)" = "CRAFT_TWICE_WOOD:2.000" ] \
	&& [ "$(get CRAFT_TWICE_PRODUCT)" = "CRAFT_TWICE_PRODUCT:1.000" ] \
	&& [ "$(get CRAFT_EVENTS)" = "CRAFT_EVENTS:1" ]; then
	pass "craft consumes configured material and creates the product at the core seam"
else
	fail "craft consumption/production wrong: $(get CRAFT_ONCE_WOOD) $(get CRAFT_ONCE_PRODUCT) $(get CRAFT_EVENTS)"
fi

# --- AC3: structure in world state, atomic failure, caller untouched --------
if [ "$(get BUILD_BOARD)" = "BUILD_BOARD:0.000" ] \
	&& [ "$(get BUILD_STRUCTURES)" = "BUILD_STRUCTURES:1" ] \
	&& [ "$(get BUILD_STRUCT_TYPE)" = "BUILD_STRUCT_TYPE:campfire" ] \
	&& [ "$(get BUILD_EVENTS)" = "BUILD_EVENTS:1" ]; then
	pass "build consumes the crafted item and adds one structure to world state"
else
	fail "build outcome wrong: $(get BUILD_BOARD) $(get BUILD_STRUCTURES) $(get BUILD_STRUCT_TYPE) $(get BUILD_EVENTS)"
fi

if [ "$(get SHORT_WOOD)" = "SHORT_WOOD:1.000" ] \
	&& [ "$(get SHORT_PRODUCT)" = "SHORT_PRODUCT:0.000" ] \
	&& [ "$(get SHORT_EVENTS)" = "SHORT_EVENTS:0" ] \
	&& [ "$(get SHORT_BUILD_STRUCTURES)" = "SHORT_BUILD_STRUCTURES:0" ] \
	&& [ "$(get CALLER_WOOD)" = "CALLER_WOOD:2.000" ] \
	&& [ "$(get CALLER_STRUCTURES)" = "CALLER_STRUCTURES:0" ]; then
	pass "unaffordable actions are atomic and never mutate caller state"
else
	fail "atomicity/caller isolation wrong: $(get SHORT_WOOD) $(get SHORT_PRODUCT) $(get SHORT_BUILD_STRUCTURES) $(get CALLER_WOOD)"
fi

# --- AC4: a single authority for the full loop -----------------------------
if [ "$(get LOOP_ELAPSED_AFTER_ACTIONS)" = "LOOP_ELAPSED_AFTER_ACTIONS:0.000" ] \
	&& [ "$(get LOOP_ELAPSED_AFTER_TICK)" = "LOOP_ELAPSED_AFTER_TICK:5.000" ] \
	&& [ "$(get LOOP_STRUCTURES_AFTER_TICK)" = "LOOP_STRUCTURES_AFTER_TICK:1" ] \
	&& [ "$(get LOOP_FRESH_STRUCTURES)" = "LOOP_FRESH_STRUCTURES:1" ] \
	&& [ "$(get WIPE_STRUCTURES)" = "WIPE_STRUCTURES:0" ]; then
	pass "gather->craft->build uses one clock/value authority and world reset owns structures"
else
	fail "single-authority check wrong: $(get LOOP_ELAPSED_AFTER_ACTIONS) $(get LOOP_ELAPSED_AFTER_TICK) $(get LOOP_FRESH_STRUCTURES) $(get WIPE_STRUCTURES)"
fi

# --- AC5: RED -> GREEN through config only ---------------------------------
green_need="$(get CRAFT_NEED_AMOUNT)"
green_once="$(get CRAFT_ONCE_PRODUCT)"
green_twice="$(get CRAFT_TWICE_WOOD)"
green_add_key="$(get CRAFT_ADD_KEY)"
green_struct="$(get BUILD_STRUCT_TYPE)"

# RED 1: change only the craft material amount; the same action must demand it.
sed -i 's/"key": "wood", "amount": 2.0/"key": "wood", "amount": 3.0/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get CRAFT_NEED_AMOUNT)" = "CRAFT_NEED_AMOUNT:3.00000" ] \
	&& [ "$(get CRAFT_ONCE_WOOD)" = "CRAFT_ONCE_WOOD:2.000" ] \
	&& [ "$(get CRAFT_ONCE_PRODUCT)" = "CRAFT_ONCE_PRODUCT:0.000" ] \
	&& [ "$(get CRAFT_TWICE_WOOD)" = "CRAFT_TWICE_WOOD:1.000" ] \
	&& [ "$(get CRAFT_TWICE_PRODUCT)" = "CRAFT_TWICE_PRODUCT:1.000" ] \
	&& [ "$(get CRAFT_ONCE_PRODUCT)" != "$green_once" ] \
	&& [ "$(get CRAFT_TWICE_WOOD)" != "$green_twice" ]; then
	pass "RED: config-only consume amount changes the recipe and blocks a free product"
else
	fail "consume amount edit did not retarget crafting: $(get CRAFT_NEED_AMOUNT) $(get CRAFT_ONCE_WOOD) $(get CRAFT_ONCE_PRODUCT) $(get CRAFT_TWICE_WOOD)"
fi

# RED 2: change only the craft product key; no code default may keep the old one.
cp "$BACKUP_S" "$SIM"
sed -i 's/"add": {"field": "inventory", "key": "board", "amount": 1.0/"add": {"field": "inventory", "key": "plank", "amount": 1.0/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get CRAFT_ADD_KEY)" = "CRAFT_ADD_KEY:plank" ] \
	&& [ "$(get CRAFT_ADD_KEY)" != "$green_add_key" ] \
	&& [ "$(get CRAFT_ONCE_PRODUCT)" = "CRAFT_ONCE_PRODUCT:1.000" ] \
	&& [ "$(get CRAFT_BOARD_LEGACY)" = "CRAFT_BOARD_LEGACY:0.000" ]; then
	pass "RED: config-only product key edit changes the crafted item"
else
	fail "product key edit did not retarget the product: $(get CRAFT_ADD_KEY) $(get CRAFT_ONCE_PRODUCT) $(get CRAFT_BOARD_LEGACY)"
fi

# RED 3: change only the structure type; the build must follow it.
cp "$BACKUP_S" "$SIM"
sed -i 's/"value": {"type": "campfire"}/"value": {"type": "stone_pit"}/' "$SIM"
CURRENT="$(snapshot)"
if [ "$(get BUILD_STRUCT_TYPE)" = "BUILD_STRUCT_TYPE:stone_pit" ] \
	&& [ "$(get BUILD_STRUCT_TYPE)" != "$green_struct" ] \
	&& [ "$(get BUILD_STRUCTURES)" = "BUILD_STRUCTURES:1" ]; then
	pass "RED: config-only structure edit changes what gets built"
else
	fail "structure type edit did not retarget building: $(get BUILD_STRUCT_TYPE)"
fi

# GREEN: restore the config; every observation returns to baseline.
cp "$BACKUP_S" "$SIM"
CURRENT="$(snapshot)"
if [ "$(get CRAFT_NEED_AMOUNT)" = "$green_need" ] \
	&& [ "$(get CRAFT_ONCE_PRODUCT)" = "$green_once" ] \
	&& [ "$(get CRAFT_TWICE_WOOD)" = "$green_twice" ] \
	&& [ "$(get CRAFT_ADD_KEY)" = "$green_add_key" ] \
	&& [ "$(get BUILD_STRUCT_TYPE)" = "$green_struct" ]; then
	pass "GREEN: restoring the config restores every observed behavior"
else
	fail "restoring config did not restore behavior: $(get CRAFT_NEED_AMOUNT) $(get CRAFT_ADD_KEY) $(get BUILD_STRUCT_TYPE)"
fi

# --- AC6: no baking values into logic --------------------------------------
hardcoded=$(grep -vE '^[[:space:]]*#' "$CORE" \
	| grep -nE '"inventory"|"wood"|"board"|"campfire"|"plank"|"structures"|"crafted"|"built"|\b2\.0\b' || true)
if [ -z "$hardcoded" ]; then
	pass "core contains no hardcoded recipe numbers or resource/structure names"
else
	fail "crafting values hardcoded in core: $hardcoded"
fi
view_owns=$(grep -vE '^[[:space:]]*#' "$VIEW" \
	| grep -niE 'craft|build|structur|inventory|gather' || true)
if [ -z "$view_owns" ]; then
	pass "the view neither owns nor mutates crafting/building state (core-only)"
else
	fail "view contains crafting/building logic: $view_owns"
fi

# --- AC7: full regression --------------------------------------------------
"$ROOT/tools/run_tests.sh" >"$TMP/suite.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'All tests passed' "$TMP/suite.log"; then
	pass "headless GUT suite is green"
else
	fail "GUT suite regressed (rc=$rc): $(tail -n 4 "$TMP/suite.log" | tr '\n' ' ')"
fi

# verify_sanity auto-discovers every tools/verify_*.sh, so it already runs this
# verifier; calling it back from here would recurse. It is checked separately.
for verifier in verify_skeleton verify_test_harness verify_simulation_core verify_day_night_phase verify_day_night_visual verify_hunger verify_health verify_permadeath verify_gathering verify_ci verify_release; do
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
