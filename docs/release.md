# itch.io release (zero cost)

This project releases on itch.io. The path is designed so that building,
exporting and uploading cost **zero cash** and require **no paid API, paid
runner or paid service**. Nothing in this repository publishes automatically
on a normal commit; a human owner must deliberately push a version tag and
must configure the credentials.

## Verified zero-cost facts

The following facts come from the verified research report
`~/Documents/hardcore-survival/研究报告-2-零成本与AI.md` (primary sources:
itch.io, Godot, Google, F-Droid, GitHub, Stripe). They are recorded here so a
release decision does not have to rediscover them.

- **itch.io has no upfront fee**: there is no upload fee, no listing fee and
  no account fee to start selling. `no upfront fee` is a property of the
  platform, not a promotional trial.
- **No approval gate**: approval does not depend on votes, likes or follows,
  and publishing is immediate. In short, `no approval needed` — posting is
  possible from day one. Post-publication moderation (e.g. itch.io's 2026
  filtering of low-quality bulk AI content) is not a pre-publication gate.
- **Custom platform cut**: since 2015 itch.io uses an open revenue-sharing
  model. The seller sets the platform cut anywhere from `0% to 100%`; the
  `default 10%` applies if you change nothing. This is a choice, not a cost.
- **Payment processing fees**: PayPal and Stripe charge a fee of
  `$0.30 + 2.9%` per transaction (international cards +1.5% and currency
  conversion +1% may apply). Because of the fixed $0.30 component, a $1 sale
  loses ~30% to fees while a $2 sale loses ~15%.
- **Minimum price**: because of that fixed fee, itch.io recommends a
  `minimum price of $2` for paid work. Price at or above this to avoid fees
  eating the proceeds.
- **F-Droid is excluded**: `F-Droid` requires the app and all its dependencies
  and build tools to be FOSS with public source, which conflicts with a
  closed-source commercial game. It is not a release channel here.
- **Google Play is optional and out of scope**: `Google Play` requires a
  one-time `$25` developer registration fee. It is deferred until mainstream
  Android reach is worth that cost; this ticket does not use it.
- **Godot + GitHub Actions are free**: Godot is MIT-licensed with no royalties;
  public-repo GitHub Actions minutes are free. Build and test cost zero cash.

## How a release happens

1. The repository owner creates the itch.io game page manually (one-time,
   free) and generates an itch.io API key in their own account.
2. The owner adds three GitHub Secrets — `ITCH_USER`, `ITCH_GAME` and
   `BUTLER_API_KEY`. The workflow references them as `${{ secrets.* }}` only.
   **Never commit a real key, token, username or game id to this repository.**
3. The owner pushes a version tag such as `v0.1.0`.
4. `.github/workflows/release.yml` runs on `ubuntu-latest`: it sets up JDK 17,
   the Android SDK and Godot 4.3 with export templates, installs the Godot
   Android build template, reuses `tools/export_aab.sh` to produce
   `build/hardcore-survival.aab`, and packages it into `dist/android/`.
5. It downloads **butler** — itch.io's free, open-source CLI — from
   `broth.itch.ovh`, then runs `butler push dist/android <user>/<game>:android`
   with `BUTLER_API_KEY` supplied from the Secret. Butler is free to download
   and use and needs no approval. Later pushes to the same channel upload only
   the diff.
6. The AAB is also attached as a GitHub Actions artifact for traceability. A
   missing or empty AAB fails the job; no placeholder is ever fabricated.

## What is deliberately NOT done here

- **Never publish from this repo automatically.** No commit, branch or merge
  triggers a release. Only a human-pushed version tag does, and only after the
  owner has configured the Secrets. This ticket does not push a tag, does not
  create or modify an itch.io page, and does not upload anything.
- **No secret values in version control.** The workflow contains references
  only; real credentials stay in GitHub Secrets and the itch.io account.
- **No fake release.** `tools/export_aab.sh` fails loudly when Godot fails or
  produces no AAB, and `tools/verify_release.sh` asserts the workflow wires
  export before push with no failure masking.
- **No Google Play, F-Droid or paid distribution.**
- **No claim about "AI saved X hours / X dollars".** Quantified AI speed-up
  claims were refuted in the research and are not part of this plan.

## Local verification and its honest limit

```
./tools/verify_release.sh   # parses/validates release.yml + docs + wiring
./tools/verify_ci.sh        # ticket 03 gate stays green
./tools/run_tests.sh        # headless GUT suite stays green
```

`verify_release.sh` proves the YAML parses, the tag trigger exists, the
workflow reuses `tools/export_aab.sh` with JDK 17 + Android SDK + Godot
templates, butler is fetched from its free host, all actions are pinned,
credentials are Secret references only, export precedes push, nothing masks a
failure, referenced scripts exist and are executable, and the docs record the
facts above.

It **cannot** prove that GitHub Actions actually ran, that the AAB built on a
runner with JDK 17 + SDK, that the Secrets resolve, or that butler reached
itch.io. Those are properties only a real CI run and a real publisher account
can prove. No local check claims otherwise.

## AAB vs APK caveat

The spec fixes Android App Bundle (`.aab`) as the canonical distributable
format (Google Play has required AAB for new apps since 2021-08). An AAB is a
store upload format and is not directly installable by sideloading. itch.io
players who want to install from the page need an APK export. Adding an APK
export preset is a separate scope decision; this ticket only reuses the
existing AAB export script and records the caveat instead of inventing a new
preset or faking an installable artifact.
