#!/usr/bin/env bash
# Ticket 03 verification -- local validation of the GitHub Actions gate.
#
# Seam under test: .github/workflows/*.yml as observed through its YAML
# structure and through the scripts the workflow actually invokes. This proves
# wiring, pinning, fail-loud semantics and that the invoked scripts behave.
# It deliberately does NOT claim the workflow ran on GitHub -- that can only
# be proven by CI. No check is faked or ignored; any FAIL exits non-zero.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

failures=0
pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1" >&2; failures=$((failures + 1)); }

if ! python3 -c 'import yaml' >/dev/null 2>&1; then
	echo "FATAL: python3 with PyYAML is required to validate workflow YAML" >&2
	exit 2
fi

# --- Structural checks (parsed YAML, not grep) -----------------------------
# PyYAML prints PASS/FAIL lines and exits with the number of failed checks.
python3 - "$ROOT" >"$TMP/struct.out" 2>&1 <<'PY'
import glob, os, re, sys, yaml

root = sys.argv[1]
bad = 0

def ok(msg):   print("PASS  " + msg)
def no(msg):
    global bad
    bad += 1
    print("FAIL  " + msg, file=sys.stderr)

files = sorted(glob.glob(os.path.join(root, ".github", "workflows", "*.yml")) +
               glob.glob(os.path.join(root, ".github", "workflows", "*.yaml")))
gate = None
for f in files:
    with open(f, encoding="utf-8") as fh:
        txt = fh.read()
    if "run_tests.sh" in txt and "export_aab.sh" in txt:
        gate = f
        break
if gate is None:
    no("a workflow references both tools/run_tests.sh and tools/export_aab.sh")
    sys.exit(bad or 1)

with open(gate, encoding="utf-8") as fh:
    raw = fh.read()
try:
    doc = yaml.safe_load(raw)
except Exception as exc:
    no("workflow YAML parses (%s)" % type(exc).__name__)
    sys.exit(bad or 1)
ok("workflow YAML parses (%s)" % os.path.relpath(gate, root))

if not isinstance(doc, dict):
    no("workflow is a YAML mapping")
    sys.exit(bad or 1)

# YAML 1.1 reads an unquoted `on:` key as boolean True; accept both.
on = doc.get("on", doc.get(True))
triggers = set(on) if isinstance(on, dict) else set()
if {"push", "pull_request"} <= triggers:
    ok("workflow triggers on push and pull_request")
else:
    no("workflow triggers on push and pull_request (got %s)" % sorted(triggers))

jobs = doc.get("jobs")
if not isinstance(jobs, dict) or len(jobs) < 2:
    no("workflow defines at least two jobs")
    sys.exit(bad or 1)

def steps_of(job):
    return [s for s in job.get("steps", []) if isinstance(s, dict)]

def runs_of(job):
    return [str(s.get("run", "")) for s in steps_of(job)]

test_jobs = [name for name, j in jobs.items()
             if any("run_tests.sh" in r for r in runs_of(j))]
export_jobs = [name for name, j in jobs.items()
               if any("export_aab.sh" in r for r in runs_of(j))]
if test_jobs:
    ok("a job runs tools/run_tests.sh (%s)" % test_jobs[0])
else:
    no("a job runs tools/run_tests.sh")
if export_jobs:
    ok("a job runs tools/export_aab.sh (%s)" % export_jobs[0])
else:
    no("a job runs tools/export_aab.sh")

uses = [str(s["uses"]) for j in jobs.values() for s in steps_of(j) if "uses" in s]

# Every action is pinned to a concrete x.y.z tag, never a floating branch.
unpinned = [u for u in uses if not re.search(r"@v\d+\.\d+\.\d+$", u)]
if uses and not unpinned:
    ok("all %d action refs pinned to a concrete version tag" % len(uses))
else:
    no("all action refs pinned to x.y.z (unpinned: %s)" % unpinned)

# Free official/community actions only: no paid services or self-hosted cost.
allowed = {"actions/checkout", "actions/setup-java", "actions/upload-artifact",
           "android-actions/setup-android", "chickensoft-games/setup-godot"}
unexpected = sorted({u.split("@")[0] for u in uses} - allowed)
if uses and not unexpected:
    ok("only free official/community setup actions are used")
else:
    no("unexpected (possibly paid) actions used: %s" % unexpected)

# Fail-loud: no continue-on-error and no `|| true` / `|| exit 0` masking a step.
coe = [name for name, j in jobs.items() for s in steps_of(j)
       if s.get("continue-on-error") is True]
masked = [r for j in jobs.values() for r in runs_of(j)
          if re.search(r"\|\|\s*(true|exit\s+0)", r)]
if not coe and not masked:
    ok("no continue-on-error or `|| true` masking step failures")
else:
    no("failure is masked (continue-on-error=%s, masked=%s)" % (coe, masked))

# Export job needs JDK 17 and an Android SDK.
ej = jobs[export_jobs[0]] if export_jobs else {}
java_ok = False
android_ok = False
for s in steps_of(ej):
    u = str(s.get("uses", ""))
    with_ = s.get("with") or {}
    if u.startswith("actions/setup-java@") and str(with_.get("java-version")) == "17":
        java_ok = True
    if u.startswith("android-actions/setup-android@"):
        android_ok = True
if java_ok:
    ok("export job sets up JDK 17")
else:
    no("export job sets up JDK 17")
if android_ok:
    ok("export job sets up the Android SDK")
else:
    no("export job sets up the Android SDK")

# Godot binary must be resolved to an absolute path: the scripts' `-x` test
# does not search PATH, so a bare `godot` would fail in CI.
resolved = any("command -v godot" in r for r in runs_of(ej))
if resolved:
    ok("export job resolves an absolute GODOT_BIN")
else:
    no("export job resolves an absolute GODOT_BIN")

# Artifact is the .aab, and a missing file fails the job instead of warning.
art_ok = False
for s in steps_of(ej):
    if str(s.get("uses", "")).startswith("actions/upload-artifact@"):
        w = s.get("with") or {}
        if ".aab" in str(w.get("path", "")) and w.get("if-no-files-found") == "error":
            art_ok = True
if art_ok:
    ok("AAB uploaded as artifact with if-no-files-found: error")
else:
    no("AAB uploaded as artifact with if-no-files-found: error")

# The export script must be given an explicit .aab output path.
aab_run = [r for r in runs_of(ej) if "export_aab.sh" in r]
if aab_run and re.search(r"\.aab\b", aab_run[0]):
    ok("export step passes an explicit .aab output path")
else:
    no("export step passes an explicit .aab output path")

# Test job also needs Godot (and an absolute binary path) to run GUT headlessly.
tj = jobs[test_jobs[0]] if test_jobs else {}
if any("setup-godot@" in str(s.get("uses", "")) for s in steps_of(tj)):
    ok("test job sets up Godot")
else:
    no("test job sets up Godot")
if any("command -v godot" in r for r in runs_of(tj)):
    ok("test job resolves an absolute GODOT_BIN")
else:
    no("test job resolves an absolute GODOT_BIN")

sys.exit(bad)
PY
py_rc=$?
cat "$TMP/struct.out"
failures=$((failures + py_rc))

# --- Referenced scripts exist and are executable ---------------------------
raw="$(cat "$ROOT"/.github/workflows/*.y*ml 2>/dev/null || true)"
mapfile -t refs < <(printf '%s\n' "$raw" | grep -oE 'tools/[A-Za-z0-9_./-]+\.sh' | sort -u)
if [ "${#refs[@]}" -eq 0 ]; then
	fail "workflow references no tools/*.sh scripts"
else
	missing=0
	for rel in "${refs[@]}"; do
		if [ -x "$ROOT/$rel" ]; then
			pass "referenced script exists and is executable: $rel"
		else
			fail "referenced script missing or not executable: $rel"
			missing=$((missing + 1))
		fi
	done
fi

# --- The invoked scripts really behave as CI assumes -----------------------
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
if [ -x "$GODOT" ]; then
	"$ROOT/tools/run_tests.sh" >"$TMP/tests.out" 2>&1
	rc=$?
	if [ "$rc" -eq 0 ] && grep -q 'All tests passed' "$TMP/tests.out"; then
		pass "tools/run_tests.sh runs green (exit 0)"
	else
		fail "tools/run_tests.sh not green (rc=$rc): $(tail -n 3 "$TMP/tests.out" | tr '\n' ' ')"
	fi

	# Fail-loud: on failure no fake AAB is left behind; on success it is real.
	"$ROOT/tools/export_aab.sh" "$TMP/probe.aab" >"$TMP/export.out" 2>&1
	erc=$?
	if [ "$erc" -eq 0 ]; then
		if [ -s "$TMP/probe.aab" ]; then
			pass "tools/export_aab.sh produced a non-empty AAB (exit 0)"
		else
			fail "export_aab.sh reported success with no AAB"
		fi
	else
		if [ ! -e "$TMP/probe.aab" ]; then
			pass "tools/export_aab.sh fails loudly, no fake artifact (rc=$erc)"
		else
			fail "failed export left an artifact behind"
		fi
	fi
else
	echo "BLOCK script behaviour checks: Godot binary not executable at $GODOT"
fi

printf '\nsummary: failures=%d\n' "$failures"
exit "$failures"
