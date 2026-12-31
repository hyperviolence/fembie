# fembie

An open-source iOS health monitoring app for the transfeminine community.
fembie can help you track HRT regimens, estimated levels, wellbeing,
and lab results. 

The app is free to use.

## Download

You can find fembie on the [App Store](https://apps.apple.com/us/app/fembie/id6819794807).
Availability depends on release status and your region.

[<img width="498" height="167" alt="5a902db97f96951c82922874" src="https://github.com/user-attachments/assets/f5278891-5340-4113-b69c-8e6786cd545f" />](https://apps.apple.com/us/app/fembie/id6819794807)


## Features

- Choose estradiol or oral micronized progesterone when adding regimens and
  individual doses; track scheduled, confirmed, skipped, or moved doses.
- Record mood, libido, and energy check-ins and overlay each check-in at its recorded time on the
  level charts.
- Show experimental progesterone estimates in a separate Levels graph below estradiol,
  with its own ng/mL axis and optional Wellbeing mapping (white in dark appearance, black in light appearance).
  This is an approximation of an approximation, including unvalidated dose scaling,
  repeat-dose accumulation, and extrapolation; it is not medical advice.
- Plot estimated estradiol levels and their rate of change, with supported
  estradiol enanthate, undecylate, and valerate intramuscular and subcutaneous
  models, plus a generic transdermal gel approximation
  using only the applied estradiol dose in mg.
- Save lab results and optionally calibrate estimates using an E2 result.
- Receive dose reminders 30 minutes, 1 hour, 3 hours, or 1 day in advance.
- Set an optional daily check-in reminder in Wellbeing.
- Receive optional notifications for estimated E2 peaks, lows, and rate-of-change
  turning points, forecast up to 90 days ahead. The nearest alerts are queued;
  open the app regularly to refresh them.
- Optionally track Left/Right injection sides for each estradiol injection regimen.
  Suggestions alternate after explicitly recorded administrations; skipped or assumed
  doses do not advance rotation, and recorded sides can be corrected.
- Track remaining estradiol injection or gel stock and oral progesterone in Stash,
  with shared estimated regimen coverage, best-before dates, and optional low-stock
  and expiry reminders. Enter the amount remaining now: only the next intake after
  addition begins consuming it, whether manually recorded or assumed taken.
  Skipped doses consume nothing. Oral estradiol inventory is not supported.
- Store tracking data locally on your device.
- Export the app's monitoring and regimen data in JSON in an LLM-friendly format,
  with a pre-loaded prompt to ask an agent of your choice to find patterns and correlations
  between the hormone levels and subjective wellbeing check-ins.

**Level predictions are mathematical estimates, not blood test measurements.**

## Requirements

- A Mac with Xcode 26.6 or later and its iOS SDK and simulator runtime.
- iOS or iPadOS 26.5 or later on a device or simulator.

The app uses Swift 6 language mode and the local `EstradiolPK` Swift package.
No external package dependencies or API keys are required.

## Run from source

```sh
git clone https://github.com/hyperviolence/fembie.git
cd fembie
open fembie.xcodeproj
```

1. Select the **fembie** scheme in Xcode.
2. Choose an iPhone or iPad simulator running iOS 26.5 or later.
3. Choose **Product → Run** (⌘R).

To run on a physical device, select your own development team under the app
target's **Signing & Capabilities** settings. Use a bundle identifier you can
sign, select your connected device, and run the app.

## Localization

The app's English source strings are collected in `fembie/Localizable.xcstrings`.
Xcode updates the catalog when exporting localizations. To refresh the extraction,
run `xcodebuild -exportLocalizations -project fembie.xcodeproj -localizationPath <output-directory> -exportLanguage en`
and review the catalog changes. Use localized resources for new user-facing text,
including strings built outside SwiftUI views. Keep saved identifiers and
user-entered names independent of translations.

Localization preparation is in progress. Some dynamically constructed strings,
including regimen reminder bodies, errors, and other display names, are still
English-only and need migration before a translated release. No translations are
included yet.

## Build and test

Build for the simulator without device signing:

```sh
xcodebuild build \
  -project fembie.xcodeproj \
  -scheme fembie \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO
```

Run the app's unit tests on an installed simulator. Replace the example device
name if needed; `xcrun simctl list devices available` lists available devices.

```sh
xcodebuild test \
  -project fembie.xcodeproj \
  -scheme fembie \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:fembieTests
```

Run the prediction package's tests independently:

```sh
cd Packages/EstradiolPK
swift test
```

For a device Release build or App Store archive, configure signing in Xcode,
select **Any iOS Device (arm64)**, and choose **Product → Archive**. Distribute
through the Organizer using your own Apple Developer account and App Store
Connect app record.

### SwiftLint

From the repository root, run the same strict lint command used by CI:

```sh
./scripts/lint.sh
```

The script downloads the official SwiftLint **0.65.1** portable tool to a temporary
folder, verifies its pinned SHA-256 and version, and removes it when finished.
It requires macOS, the active Xcode toolchain, and network access; no global
installation or application dependency is added. `.swiftlint.yml` retains all
default rules and enables `force_unwrapping`. It covers the app, application and UI tests, and the complete
`EstradiolPK` package including its manifest and tests. Only generated SwiftPM
and Xcode output directories are excluded.

`.swiftlint-baseline.json` records **220 existing findings** as legacy debt:
217 default-rule findings and 3 force-unwrap findings across 86 files. These
findings have not been fixed. Strict lint fails on new findings, including new
warnings; CI never updates the baseline or changes Swift source.

To deliberately regenerate the baseline after reviewing the full set of current
findings, run:

```sh
./scripts/lint.sh --update-baseline
./scripts/lint.sh
```

The update command captures all findings without reading the old baseline. It
exits unsuccessfully while findings exist, but still writes the baseline; run the
second command separately afterward. Review the baseline diff with the related
source changes before committing. Do not refresh it merely to make CI pass.

### Required pull request checks

[The build workflow](.github/workflows/build.yml) runs strict lint, the unsigned
simulator build, and tests as independent jobs for every pull request targeting
`main`, pushes to `main`, merge queue groups, and manual runs. Its stable status
checks are **SwiftLint**, **iOS Simulator build**, and **Tests**. All three use the
`macos-26` runner's default Xcode and log the selected toolchain; the lint command
also logs its verified SwiftLint version. A failed check does not skip the other
jobs.

**Tests** runs the complete `EstradiolPK` package suite with SwiftPM and the
`fembieTests` app unit-test target using `python3 scripts/run_app_tests.py`. The
helper reads the app's resolved deployment minimum and the selected simulator SDK,
then creates a temporary iPhone from the newest available installed iOS runtime
within those bounds and its supported device types. It allows up to 10 minutes for
a cold boot and initial data migration, then up to 15 minutes for app tests using
that device's explicit UUID. The Tests job has a 35-minute limit for package tests,
setup, app tests, and cleanup. The helper shuts down and deletes only its owned
device afterward. Default simulator devices are not required. The helper logs the
runtime inventory and fails if no compatible runtime or iPhone type is installed;
it does not download runtimes or skip tests. CI also runs the helper's stdlib unit
tests with `python3 -m unittest discover -s scripts/tests -v`. UI tests are excluded.
Both test suites are attempted even if the package tests fail; either suite failing makes **Tests** fail.

Merge enforcement is configured separately in GitHub's `main` ruleset: require
**SwiftLint**, **iOS Simulator build**, and **Tests** from GitHub Actions, require
the branch to be up to date, and retain the existing rules and no-bypass policy.
A PR must remain unmergeable while any required check is missing, pending, or
failing. Bootstrap **Tests** by opening the workflow PR, verifying all three real
checks succeed on its final commit, then adding **Tests** with its observed GitHub
Actions app identity to the existing required-check rule while preserving both
existing checks and all other settings. A workflow file alone does not enforce
merging. Manual runs become available once the workflow is on the default branch.
Existing PRs need an update or reopen after the workflow reaches `main` to trigger
the new check.

## Project structure

- `fembie/Features`: Levels, Regimen, Stash, Wellbeing, Labs, and Settings screens and logic.
- `fembie/Domain`: regimen, injection, check-in, and lab-result data types.
- `fembie/Persistence`: local storage and repository interfaces.
- `fembie/Services`: injection scheduling and local notifications.
- `Packages/EstradiolPK`: prediction models and their numerical tests.
- `fembieTests`: application logic, persistence, and chart regression tests.

## Backup timestamp precision

New JSON exports use **format version 5**, including Stash stock, usage, reconciliation
boundaries, reminder preferences, and optional injection-side metadata. Every date is a JSON number containing
seconds since **2001-01-01 00:00:00 UTC** (Foundation's reference epoch), preserving
the exact `Date` value used by local storage and scheduling. These are not Unix
seconds. This avoids dropping fractional recurrence times when restoring a backup.
Older app versions reject version 5; update fembie before restoring a new backup.

The importer still reads version 1 and 2 backups with their original ISO 8601 date
strings, and version 3 and 4 backups with numeric reference-epoch dates, including legacy
estradiol and progesterone records. Missing injection sides remain unknown and side
tracking starts disabled. It rejects a backup
whose saved recurring dates cannot be extended consistently before replacing local
data. Previously truncated fractions cannot be recovered; this check prevents a
known-invalid historical backup from replacing healthy tracking data. The existing
repair for older confirmed-date records remains available during regimen loading.
Local files retain optional side metadata. iCloud snapshots containing side settings or
recorded sides require sync version 3. This compatibility fence remains after disabling
tracking, deleting doses or regimens, importing older backups, and resetting regimen
data. Update every syncing device before using injection-side tracking; older clients
reject these snapshots instead of removing fields they do not understand.

Stash requires sync version 4. Update every syncing device before using Stash;
its compatibility fence remains after removing stock or resetting Stash. Restoring
a version 1–4 backup preserves existing Stash stock and settled usage and starts a
new reconciliation boundary, so restored elapsed schedules do not consume it again.
A version 5 backup includes Stash explicitly, including when empty, and replaces it
on restore. Resetting regimens preserves stock and settled usage; the separately
confirmed Stash reset clears stock and its usage history.

Stash estimates combine matching overlapping regimens against one pool and allocate
the earliest-expiring usable stock first. Injection concentrations use mg/mL and mL;
gel uses mg/mL with mL or mg/g with g, without an assumed density conversion. Oral
progesterone uses mg per whole capsule and a whole capsule count. The selected
best-before day is usable through its end in the time zone recorded when added.
Historical shortages remain recorded when later stock is added. Correct remaining
stock by removing a lot and adding its current amount as a new lot.

Low-stock and expiry signals remain visible in the app without notification
permission. Optional reminders share the system's notification queue with dose,
check-in, and Levels reminders; open fembie regularly to refresh them. Lead times
support days, weeks, and calendar months. Background refresh or delivery is not
guaranteed.


## Documentation

- [Architecture](Docs/Architecture.md): app structure, storage, predictions,
  notifications, and optional iCloud sync, including release setup.
- [Privacy policy](Docs/PrivacyPolicy.md): data practices and user choices;
  this policy is also linked from the app.
- [Model evidence](Packages/EstradiolPK/Evidence/README.md): the seven model
  notes covering equations, sources, assumptions, and validation limits.
- [Oral progesterone research prototype](Research/Progesterone/README.md): offline,
  unvalidated fit of digitized single-dose group means.
- [Agent guide](AGENTS.md): repository conventions for Swift and SwiftUI work.

## License and community access

fembie is licensed under **GNU GPL v3 only**, with an additional permission for
Apple App Store distribution. See [LICENSE](LICENSE) for the complete terms.
Distributed derivatives must remain under GPL v3 and provide their corresponding
source to recipients. Private modifications and independent applications are
not automatically subject to that requirement.

The official app's features are free to use. This is our community
access commitment, separate from the license: GPL permits others to charge for
redistribution while preserving recipients' rights to use, modify, and share
the software.

Contributions to fembie's own code are intended to use the same GPL v3 license
and App Store permission. Retain existing copyright and third-party notices.

The enanthate, valerate, and undecylate prediction
models are native Swift ports/adaptations of
[Estrannaise](https://github.com/WHSAH/estrannaise.js). The original model code
and parameters are MIT licensed, Copyright © 2025 alix. Their license remains in
[LICENSE-Estrannaise.txt](Packages/EstradiolPK/LICENSE-Estrannaise.txt) and must
be preserved in source and compiled distributions.

The generic gel model is an original experimental approximation combining
EstroGel and Divigel label summaries. It requires no brand selection and is not
clinically validated. Its construction, assumptions and limitations are recorded
in [TransdermalGel.md](Packages/EstradiolPK/Evidence/TransdermalGel.md).

The intramuscular undecylate port and its evidence limitations are documented in
[UndecylateIntramuscular.md](Packages/EstradiolPK/Evidence/UndecylateIntramuscular.md).
Numerical agreement with upstream models is not clinical validation.
The [experimental undecylate SC adaptation](Packages/EstradiolPK/Evidence/UndecylateSubcutaneous.md)
assumes a 10% lower IM depot release rate; it is not fitted to SC data, does not
account for carrier oil, and is not clinically validated.

The [experimental valerate SC approximation](Packages/EstradiolPK/Evidence/ValerateSubcutaneous.md)
is an approximation of an approximation: an IM fit with an assumed 10% lower
depot release rate, not fitted to SC data or clinically validated. It does not
account for carrier oil. Both EV SC dose-entry flows and model information
show these limitations.
