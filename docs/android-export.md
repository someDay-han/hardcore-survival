# Android AAB export

## What is in this repo

- `project.godot` — minimal Godot 4.3 project; main scene is `res://Main.tscn`.
- `Main.tscn` / `Main.gd` — empty main scene with a one-line `MAIN_SCENE_READY`
  print used only as a smoke-test heartbeat.
- `export_presets.cfg` — preset named `Android`, platform `Android`,
  `gradle_build/use_gradle_build=true` and `gradle_build/export_format=1`
  (AAB). Keystore fields are intentionally all empty and `package/signed=false`
  so a release export does not require a signing keystore; signing must be
  configured in CI for any distributable build.
- `tools/export_aab.sh [output.aab]` — single export entry point. Propagates
  Godot's exit code, deletes partial output, and returns non-zero if Godot
  exits 0 but no non-empty AAB exists.
- `tools/verify_skeleton.sh` — headless verification of the ticket's three
  acceptance criteria through the Godot CLI only.

Set `GODOT_BIN` to override the Godot binary; it defaults to
`/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64`.

## Exact local limitation (2026-12-10, verified)

A real AAB **cannot be produced on this machine**. Godot 4.3's Gradle-based
Android export requires the Android build template plus a JDK (Godot 4
requires JDK 17) and the Android SDK with build-tools/Gradle. All are absent.
The exact Godot diagnostic is:

```
ERROR: Cannot export project with preset "Android" due to configuration errors:
No export template found at the expected path:
/home/ubuntu/.local/share/godot/export_templates/4.3.stable/android_source.zip
Android build template not installed in the project. Install it from the Project menu.
A valid Java SDK path is required in Editor Settings.
A valid Android SDK path is required in Editor Settings.
```

- `java -version` → `java: command not found`
- `ANDROID_HOME` and `ANDROID_SDK_ROOT` are unset; no SDK directory exists.
- No `android_source.zip` export template is installed.

Importantly, Godot reports **no preset configuration error** (no complaint
about AAB requiring Gradle, nor about keystore settings), and the `ConfigFile`
check passes — so the preset itself is valid. Consequently `tools/export_aab.sh` exits non-zero and keeps no artifact. The
preset is still verified without those tools: Godot parses
`export_presets.cfg` through its own `ConfigFile` and
`tools/check_export_preset.gd` asserts the Android + AAB settings. Producing
the AAB itself must happen in CI (ticket 03) where JDK 17 and Android SDK are
installed by the runner. No success is claimed for the artifact locally.

## Commands and observed results

```
# Godot version
/home/ubuntu/tools/godot4/Godot_v4.3-stable_linux.x86_64 --headless --version
# -> 4.3.stable.official.77dcf97d8

# Full verification
./tools/verify_skeleton.sh
# -> AC1 PASS, preset PASS, failure-path PASS, AC2 BLOCK (JDK/SDK absent)
```

## Failure semantics

Godot's export command exits non-zero on failure and `tools/export_aab.sh`
propagates that code after removing any partial output. There is no static
placeholder AAB and no fallback to APK: the wrapper rejects any output path
not ending in `.aab`.
