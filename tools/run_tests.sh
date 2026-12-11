#!/usr/bin/env bash
# The one local command to run the headless GUT suite.
# Contract: exit 0 only if GUT actually ran at least one test and all passed;
# any failing test, empty run, or harness error exits non-zero. Never fakes green.
# Vendored runner: GUT 9.4.0 (MIT, github.com/bitwes/Gut @ ca6cf20) for Godot 4.3.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

if [ ! -x "$GODOT" ]; then
	echo "run_tests: Godot binary not executable: $GODOT" >&2
	exit 2
fi
if [ ! -f "$ROOT/addons/gut/gut_cmdln.gd" ] || [ ! -f "$ROOT/.gutconfig.json" ]; then
	echo "run_tests: vendored GUT runner or .gutconfig.json is missing" >&2
	exit 2
fi

# A fresh checkout has no .godot/ global class cache; build it headlessly first.
"$GODOT" --headless --path "$ROOT" --editor --quit >"$TMP/import.log" 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then
	echo "run_tests: failed to prepare project (rc=$rc)" >&2
	tail -n 8 "$TMP/import.log" >&2
	exit "$rc"
fi

set +e
"$GODOT" --headless --path "$ROOT" --script res://addons/gut/gut_cmdln.gd -- \
	-gdir=res://test -gexit -glog=1 -gdisable_colors >"$TMP/suite.log" 2>&1
rc=$?
set -e
cat "$TMP/suite.log"

# GUT exits 0 when it finds no tests; that is not a green suite.
if grep -q 'Nothing was run' "$TMP/suite.log"; then
	echo "run_tests: GUT found no tests - refusing to report success" >&2
	exit 1
fi
count="$(sed -n 's/^Tests[[:space:]]\+\([0-9][0-9]*\).*/\1/p' "$TMP/suite.log" | tail -n 1)"
if [ -z "$count" ] || [ "$count" -lt 1 ]; then
	echo "run_tests: GUT summary reports no tests - refusing to report success" >&2
	exit 1
fi
if grep -q 'class_names have not been imported' "$TMP/suite.log"; then
	echo "run_tests: GUT class cache is broken - refusing to report success" >&2
	exit 1
fi
# GUT prints these totals only when non-zero. A script/parse error can leave
# GUT exit 0 with "Testing passed" while the suite actually had errors,
# warnings, risky/pending tests, or failures. Never report that as green.
issues="$(grep -E '^[[:space:]]*(Errors|Warnings|Deprecated|Failing|Risky/Pending)[[:space:]]+[0-9]+' "$TMP/suite.log" || true)"
# GUT can log a SCRIPT ERROR (e.g. calling a nonexistent method) without
# counting it as a failed assertion — a false green. Treat it as a failure.
script_errors="$(grep -E 'SCRIPT ERROR|Parse Error' "$TMP/suite.log" || true)"
if [ -n "$script_errors" ]; then
	issues="${issues}${issues:+$'\n'}${script_errors}"
fi
if [ -n "$issues" ]; then
	echo "run_tests: GUT reported non-zero issue totals - refusing to report success" >&2
	echo "$issues" >&2
	exit 1
fi
if [ "$rc" -ne 0 ]; then
	echo "run_tests: $count test(s) ran, GUT exited $rc" >&2
	exit "$rc"
fi

echo "run_tests: $count test(s) passed"
exit 0
