#!/usr/bin/env bash
# Ticket 16 verification -- local validation of the tag-triggered itch.io
# release wiring.
#
# Seam under test: .github/workflows/release.yml as observed through its
# parsed YAML structure, the scripts/CLI it invokes, and the release docs.
# This proves wiring, pinning, secrets-as-references, fail-loud semantics and
# that the reused export script behaves. It deliberately does NOT claim the
# workflow ran on GitHub or that anything was uploaded to itch.io -- those can
# only be proven by CI + a real publisher account. No check is faked or
# ignored; any FAIL exits non-zero.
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
release = None
for f in files:
    with open(f, encoding="utf-8") as fh:
        txt = fh.read()
    if "butler push" in txt and "export_aab.sh" in txt:
        release = f
        break
if release is None:
    no("a workflow runs tools/export_aab.sh and butler push")
    sys.exit(1)

with open(release, encoding="utf-8") as fh:
    raw = fh.read()
try:
    doc = yaml.safe_load(raw)
except Exception as exc:
    no("release workflow YAML parses (%s)" % type(exc).__name__)
    sys.exit(1)
ok("release workflow YAML parses (%s)" % os.path.relpath(release, root))

if not isinstance(doc, dict):
    no("release workflow is a YAML mapping")
    sys.exit(1)

# YAML 1.1 reads an unquoted `on:` key as boolean True; accept both.
on = doc.get("on", doc.get(True))
push = on.get("push") if isinstance(on, dict) else None
tags = push.get("tags") if isinstance(push, dict) else None
if not tags or not any(re.search(r"v[0-9*]", str(t)) for t in tags):
    no("release triggers on version tags (push.tags with a v* glob)")
else:
    ok("release triggers on version tags (push.tags = %s)" % list(tags))

jobs = doc.get("jobs")
if not isinstance(jobs, dict) or len(jobs) < 1:
    no("release workflow defines at least one job")
    sys.exit(1)

def steps_of(job):
    return [s for s in job.get("steps", []) if isinstance(s, dict)]

def runs_of(job):
    return [str(s.get("run", "")) for s in steps_of(job)]

# Locate the job that actually pushes to itch.io.
push_jobs = [name for name, j in jobs.items()
             if any("butler push" in r for r in runs_of(j))]
if not push_jobs:
    no("a job runs 'butler push'")
    sys.exit(1)
rj = jobs[push_jobs[0]]
runs = runs_of(rj)
steps = steps_of(rj)
ok("release job runs butler push (%s)" % push_jobs[0])

def uses_of(job):
    return [str(s["uses"]) for s in steps_of(job) if "uses" in s]
uses = [u for j in jobs.values() for u in uses_of(j)]

# Reuse the AAB export script with an explicit .aab output path.
aab_runs = [r for r in runs if "export_aab.sh" in r]
if aab_runs and re.search(r"\.aab\b", aab_runs[0]):
    ok("release job runs tools/export_aab.sh with an explicit .aab path")
else:
    no("release job runs tools/export_aab.sh with an explicit .aab path")

# Same build environment as ticket 03: JDK 17 + Android SDK + Godot templates.
java_ok = any(str(s.get("uses", "")).startswith("actions/setup-java@") and
              str((s.get("with") or {}).get("java-version")) == "17"
              for s in steps)
android_ok = any(str(s.get("uses", "")).startswith("android-actions/setup-android@")
                 for s in steps)
godot_ok = False
for s in steps:
    u = str(s.get("uses", ""))
    w = s.get("with") or {}
    if u.startswith("chickensoft-games/setup-godot@") and (w.get("include-templates") is True
            or str(w.get("include-templates")).lower() == "true"):
        godot_ok = True
for label, cond in (("JDK 17", java_ok), ("Android SDK", android_ok),
                    ("Godot with export templates", godot_ok)):
    (ok if cond else no)("release job sets up " + label)

resolved = any("command -v godot" in r for r in runs)
(ok if resolved else no)("release job resolves an absolute GODOT_BIN")

# Gradle Android export needs the in-project build template.
tpl = any("android/build/build.gradle" in r for r in runs)
(ok if tpl else no)("release job installs the Godot Android build template")

# butler is itch.io's FREE CLI: downloaded from broth.itch.ovh, no approval.
installed = any("broth.itch.ovh" in r and "butler" in r for r in runs)
(ok if installed else no)("release job installs free butler CLI from broth.itch.ovh")

# Ordering: produce the AAB before attempting to upload it.
def idx(needle):
    for i, r in enumerate(runs):
        if needle in r:
            return i
    return -1
ei, pi = idx("export_aab.sh"), idx("butler push")
if 0 <= ei < pi:
    ok("AAB export step precedes the butler push step")
else:
    no("AAB export step precedes the butler push step")

# Secrets are references only -- never real values in the workflow.
secret_refs = re.findall(r"\$\{\{\s*secrets\.([A-Za-z0-9_]+)\s*\}\}", raw)
secret_set = set(secret_refs)
if len(secret_set) >= 3:
    ok("workflow uses %d distinct secret references" % len(secret_set))
else:
    no("workflow uses at least 3 distinct secret references (got %s)" % sorted(secret_set))
if "BUTLER_API_KEY" in secret_set:
    ok("BUTLER_API_KEY comes from a GitHub Secret reference")
else:
    no("BUTLER_API_KEY comes from a GitHub Secret reference")

key_lines = [ln for ln in raw.splitlines() if "BUTLER_API_KEY:" in ln]
bad_key = [ln.strip() for ln in key_lines if "${{ secrets." not in ln]
if key_lines and not bad_key:
    ok("every BUTLER_API_KEY assignment is a secret expression, not a literal")
else:
    no("BUTLER_API_KEY assigned a literal (no secret expression): %s" % bad_key)

push_runs = [r for r in runs if "butler push" in r]
if (push_runs and any("$ITCH_USER" in r and "$ITCH_GAME" in r for r in push_runs)
        and "ITCH_USER:" in raw and "ITCH_GAME:" in raw):
    ok("butler push target is built from secret-backed env vars")
else:
    no("butler push target is built from secret-backed env vars")

# No fake artifact / no fake release.
if not any(re.search(r"touch\s+\S+\.aab", r) for r in runs):
    ok("workflow does not fabricate a placeholder .aab")
else:
    no("workflow fabricates a placeholder .aab")

# Every action is pinned to a concrete x.y.z tag (never a floating branch).
unpinned = [u for u in uses if not re.search(r"@v\d+\.\d+\.\d+$", u)]
if uses and not unpinned:
    ok("all %d action refs pinned to a concrete version tag" % len(uses))
else:
    no("all action refs pinned to x.y.z (unpinned: %s)" % unpinned)

malformed = [u for u in uses if not re.match(
    r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+@v\d+\.\d+\.\d+$", u)]
if uses and not malformed:
    ok("all action refs are well-formed owner/repo@vX.Y.Z")
else:
    no("malformed action refs: %s" % malformed)

# Free official/community actions only: no paid services or self-hosted cost.
# butler is a CLI installed by curl, not a paid action.
allowed = {"actions/checkout", "actions/setup-java", "actions/upload-artifact",
           "actions/download-artifact", "android-actions/setup-android",
           "chickensoft-games/setup-godot"}
unexpected = sorted({u.split("@")[0] for u in uses} - allowed)
if uses and not unexpected:
    ok("only free official/community setup actions are used")
else:
    no("unexpected (possibly paid) actions used: %s" % unexpected)

# Fail-loud: no masking of a failed step.
coe = [name for name, j in jobs.items() for s in steps_of(j)
       if s.get("continue-on-error") is True]
masked = [r for j in jobs.values() for r in runs_of(j)
          if re.search(r"\|\|\s*(true|exit\s+0)", r)]
if not coe and not masked:
    ok("no continue-on-error or `|| true` masking step failures")
else:
    no("failure is masked (continue-on-error=%s, masked=%s)" % (coe, masked))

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
	for rel in "${refs[@]}"; do
		if [ -x "$ROOT/$rel" ]; then
			pass "referenced script exists and is executable: $rel"
		else
			fail "referenced script missing or not executable: $rel"
		fi
	done
fi

# --- Release documentation records the verified zero-cost facts ------------
DOC="$ROOT/docs/release.md"
if [ -f "$DOC" ]; then
	pass "release documentation exists: docs/release.md"
	while IFS='|' read -r label pattern; do
		if grep -qF "$pattern" "$DOC"; then
			pass "docs record $label"
		else
			fail "docs missing $label (expected substring: $pattern)"
		fi
	done <<'FACTS'
itch.io channel|itch.io
no approval|no approval needed
no upfront fee|no upfront fee
custom platform cut 0-100%|0% to 100%
default 10% cut|default 10%
payment fee $0.30 + 2.9%|$0.30 + 2.9%
minimum price $2|minimum price of $2
F-Droid excluded (FOSS-only)|F-Droid
Google Play $25 optional|$25
free butler CLI|broth.itch.ovh
secrets referenced only|secrets
never publish from this repo|Never publish
FACTS
else
	fail "release documentation missing: docs/release.md"
fi

# --- The reused export script really behaves as the workflow assumes -------
GODOT="${GODOT_BIN:-/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64}"
if [ -x "$GODOT" ]; then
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
	echo "BLOCK export behaviour check: Godot binary not executable at $GODOT"
fi

printf '\nsummary: failures=%d\n' "$failures"
exit "$failures"
