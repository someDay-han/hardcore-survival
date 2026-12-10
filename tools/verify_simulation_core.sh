#!/usr/bin/env bash
# Ticket 04 acceptance checks. Exercises the public contract only:
#   AC1 - core source has no rendering/resource/platform references and
#         implements no concrete survival rules (contract only)
#   AC2 - the shipped runtime config is actually read and drives tick()
#   AC3 - RED->GREEN: changing a config value changes the observed output,
#         restoring it changes the output back (no logic edit involved)
#   AC4 - the full headless GUT suite is green
# Any FAIL makes this script exit non-zero. Nothing is faked or ignored.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
CONFIG="$ROOT/config/simulation.json"
CORE="$ROOT/simulation/simulation_core.gd"
PROBE="res://tools/probe_simulation_core.gd"
BACKUP="$(mktemp)"
TMP="$(mktemp -d)"
trap 'cp "$BACKUP" "$CONFIG" 2>/dev/null; rm -rf "$TMP" "$BACKUP"' EXIT
cp "$CONFIG" "$BACKUP"

failures=0
pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1" >&2; failures=$((failures + 1)); }

if [ ! -x "$GODOT" ]; then
	echo "FATAL: Godot binary not executable: $GODOT" >&2
	exit 2
fi

probe() {
	"$GODOT" --headless --path "$ROOT" --script "$PROBE" 2>&1 | grep 'TICK_PROBE:' | tail -n 1
}

# --- AC1: purity and contract-only scope -----------------------------------
forbidden=$(grep -vE '^[[:space:]]*#' "$CORE" | grep -nE 'Node|ResourceLoader|load\(|preload\(|FileAccess|JSON|OS\.|Input|DisplayServer|Android|class_name' || true)
if [ -z "$forbidden" ]; then
	pass "core source has no rendering, resource-loading or platform references"
else
	fail "core references forbidden APIs: $forbidden"
fi

rules=$(grep -viE '^[[:space:]]*#' "$CORE" | grep -niE 'hunger|sanity|health|charlie|darkness|daylight|night|phase|light' || true)
if [ -z "$rules" ]; then
	pass "core implements no concrete survival rules (contract only)"
else
	fail "core contains concrete rule logic: $rules"
fi

# --- AC2: shipped config drives the tick -----------------------------------
shipped="$(probe)"
if [ "$shipped" = "TICK_PROBE:2.000" ]; then
	pass "shipped config is read and drives tick (1.0/s * 2s = 2.000)"
else
	fail "shipped config did not drive tick: '$shipped'"
fi

# --- AC3: RED -> GREEN -> RED by changing only the config -------------------
sed -i 's/"per_second": 1.0/"per_second": 4.0/' "$CONFIG"
changed="$(probe)"
if [ "$changed" = "TICK_PROBE:8.000" ]; then
	pass "RED: replacing config value changes behavior (4.0/s * 2s = 8.000)"
else
	fail "config change did not change behavior: '$changed'"
fi

cp "$BACKUP" "$CONFIG"
restored="$(probe)"
if [ "$restored" = "TICK_PROBE:2.000" ]; then
	pass "GREEN: restoring config restores behavior (2.000)"
else
	fail "restoring config did not restore behavior: '$restored'"
fi

# --- AC4: full suite regression --------------------------------------------
"$ROOT/tools/run_tests.sh" >"$TMP/suite.log" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'All tests passed' "$TMP/suite.log"; then
	pass "headless GUT suite is green"
else
	fail "GUT suite regressed (rc=$rc): $(tail -n 4 "$TMP/suite.log" | tr '\n' ' ')"
fi

printf '\nsummary: failures=%d\n' "$failures"
exit "$failures"
