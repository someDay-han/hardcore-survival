#!/usr/bin/env bash
# Single entry point for a release Android App Bundle export.
# Fails loudly: never leaves a partial/empty artifact and never reports
# success unless Godot exited 0 AND a non-empty .aab exists.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
OUT="${1:-$ROOT/build/hardcore-survival.aab}"

if [ ! -x "$GODOT" ]; then
	echo "export_aab: Godot binary not executable: $GODOT" >&2
	exit 2
fi

case "$OUT" in
*.aab) ;;
*) echo "export_aab: output must end in .aab (got: $OUT)" >&2; exit 2 ;;
esac

mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"

set +e
"$GODOT" --headless --path "$ROOT" --verbose --export-release "Android" "$OUT"
rc=$?
set -e

if [ "$rc" -ne 0 ]; then
	rm -f "$OUT"
	echo "export_aab: Godot export failed (exit $rc); no AAB produced." >&2
	exit "$rc"
fi

if [ ! -s "$OUT" ]; then
	rm -f "$OUT"
	echo "export_aab: Godot exited 0 but AAB is missing or empty: $OUT" >&2
	exit 1
fi

echo "export_aab: wrote $OUT ($(stat -c%s "$OUT") bytes)"
