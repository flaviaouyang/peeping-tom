# AGENTS.md

Peeping Tom: a read-only macOS menu bar app that shows what runs in the background and when. Personal open source project of Flavia Ouyang (repo `flaviaouyang/peeping-tom`, private until she makes it public; MIT).

## Start here

1. Read `dev/` (git-ignored): `plan.md` (milestones), `todo.md`, `progress.md`, `HUMAN.md` (items waiting on Flavia), `designs/`.
2. Run `./scripts/check.sh` before and after changes.

## Layout

- `Sources/PeepingTomCore/`: everything testable. Plist parsing (`LaunchdPlist`), cron parsing (`Crontab`), the shared schedule model and next-fire search (`CalendarSchedule`), `launchctl` output parsers (`Launchctl`), discovery (`JobCatalog`), the timeline (`Timeline`), plain-English summaries (`Describe.swift`).
- `Sources/PeepingTom/`: the menu bar app (AppKit status item with a SwiftUI popover). Keep it thin.
- `Sources/ptom/`: a command-line listing used to check the core against the real machine.
- `Tests/PeepingTomCoreTests/`: Swift Testing.
- `scripts/check.sh`: lint, build, test. `scripts/bundle.sh`: builds `build/PeepingTom.app`, ad-hoc signed.

## Rules

- **Read-only.** Never create, edit, load, unload, start or stop a job. Revealing a file in Finder or opening a log is fine.
- **No Xcode.** Only the Command Line Tools are installed: SwiftPM only, no asset catalogs, no `xcodebuild`.
- **Test fixtures are synthetic** (`com.example.*`). Never put real labels or paths from Flavia's Mac in tests, docs, screenshots or designs: the repo is meant to go public.
- **Semantics come from the man pages** (`man launchd.plist`, `man 5 crontab`): a missing calendar key is a wildcard, Weekday 0 and 7 are Sunday, Day and Weekday both set means either matches.
- **`launchctl print` output is undocumented**: parsers skip lines they don't recognize.
- Swift style: `swift format` with `.swift-format` (4 spaces, 120 columns); DocC comments (`- Parameters:`, `- Returns:`) on public API; 24-hour times in the UI.
- No hosted CI and no paid service without Flavia's yes (see `dev/HUMAN.md`).
- Git: branch, pull request, Flavia merges. No attribution trailers in commits or pull requests.

## Known issues

- If `swift test` fails with "plugin for module 'TestingMacros' not found", the build cache is stale: `rm -rf .build`.
