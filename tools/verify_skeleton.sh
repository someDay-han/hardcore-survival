#!/usr/bin/env bash
# Ticket 01 verification. Tests external behaviour through the Godot CLI only:
#   AC1 - project imports and the main scene runs headlessly
#   AC2 - the export flow yields a non-empty .aab
#   AC3 - a failed export exits non-zero and leaves no artifact behind
# Any FAIL makes this script exit non-zero. BLOCK means a precondition for
# AC2 is absent locally and is reported with the exact reason (never faked).
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

failures=0
blocks=0

pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1" >&2; failures=$((failures + 1)); }
block() { printf 'BLOCK %s\n' "$1"; blocks=$((blocks + 1)); }

if [ ! -x "$GODOT" ]; then
	echo "FATAL: Godot binary not executable: $GODOT" >&2
	exit 2
fi

# --- AC1a: Godot can open/import the project -------------------------------
"$GODOT" --headless --path "$ROOT" --editor --quit >"$TMP/import.out" 2>&1
rc=$?
if [ "$rc" -eq 0 ]; then
	pass "Godot imports project headlessly"
else
	fail "Godot cannot import project (rc=$rc): $(tail -n 4 "$TMP/import.out" | tr '\n' ' ')"
fi

# --- AC1b: the main scene actually runs -----------------------------------
"$GODOT" --headless --path "$ROOT" --quit-after 2 >"$TMP/run.out" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'MAIN_SCENE_READY' "$TMP/run.out"; then
	pass "main scene runs headlessly"
else
	fail "main scene did not run headlessly (rc=$rc): $(tail -n 4 "$TMP/run.out" | tr '\n' ' ')"
fi

# --- preset is parseable and selects AAB ----------------------------------
"$GODOT" --headless --path "$ROOT" --script "$ROOT/tools/check_export_preset.gd" >"$TMP/preset.out" 2>&1
rc=$?
if [ "$rc" -eq 0 ] && grep -q 'PRESET_CHECK:OK' "$TMP/preset.out"; then
	pass "Android export preset parses and is configured for AAB"
else
	fail "Android AAB export preset invalid (rc=$rc): $(tail -n 4 "$TMP/preset.out" | tr '\n' ' ')"
fi

# --- AC2 / AC3: real export through the wrapper ---------------------------
AAB="$TMP/hardcore-survival.aab"
if [ ! -x "$ROOT/tools/export_aab.sh" ]; then
	fail "export wrapper tools/export_aab.sh is missing or not executable"
else
export_rc=0
"$ROOT/tools/export_aab.sh" "$AAB" >"$TMP/export.out" 2>&1 || export_rc=$?

if [ "$export_rc" -eq 0 ]; then
	if [ -s "$AAB" ]; then
		pass "AAB artifact produced and non-empty ($(stat -c%s "$AAB") bytes)"
	else
		fail "export reported success but AAB is missing or empty"
	fi
else
	# A failure must be loud and must not leave a fake artifact (AC3).
	if [ -e "$AAB" ]; then
		fail "failed export left an artifact behind (silent fallback)"
	else
		pass "failed export exits non-zero and leaves no artifact (rc=$export_rc)"
	fi

	if ! command -v java >/dev/null 2>&1 || { [ -z "${ANDROID_HOME:-}" ] && [ -z "${ANDROID_SDK_ROOT:-}" ]; }; then
		block "AC2 not verifiable locally: JDK/Android SDK absent. Godot said: $(tail -n 3 "$TMP/export.out" | tr '\n' ' ')"
	else
		fail "export failed with a JDK/Android SDK present: $(tail -n 4 "$TMP/export.out" | tr '\n' ' ')"
	fi
fi
fi

printf '\nsummary: failures=%d blocks=%d\n' "$failures" "$blocks"
exit "$failures"
