# AGENTS.md

Peeping Tom: a read-only macOS menu bar app that shows what runs in the background and when. Personal open source project of Flavia Ouyang (repo `flaviaouyang/peeping-tom`, private until she makes it public; MIT).

## Start here

1. If `dev/` exists, read it first. It holds the maintainer's local notes, git-ignored and not in the repository: `plan.md` (milestones), `todo.md`, `progress.md`, `HUMAN.md` (items waiting on Flavia), `designs/`.
2. Run `./scripts/check.sh` before and after changes.

## Layout

- `Sources/PeepingTomCore/`: everything testable. Plist parsing (`LaunchdPlist`), cron parsing (`Crontab`), the shared schedule model and next-fire search (`CalendarSchedule`), 12- or 24-hour times (`ClockStyle`), `launchctl` output parsers (`Launchctl`), discovery (`JobCatalog`), where a job comes from (`JobOrigin`: the git repository under the home folder that holds what it runs, or its app), the home folders never probed (`GuardedFolders`), the timeline (`Timeline`), the schedule's sections and what the user has hidden from the list (`Hiding`: jobs and whole sections, saved in the app's preferences; the jobs themselves are untouched), plain-English summaries (`Describe.swift`), time labels (`TimeText`), app-local shortcuts (`Shortcuts`), SVG path data with curves and arcs for the Dial icons (`PathData`), the six approved palettes, colour mixing and a WCAG contrast check (`Palette`), the saved appearance mode and light and dark palette choices (`Appearance`), the schedule rows under the pointer and the keyboard (`RowFocus`) and the scroll that shows a picked row clear of the fade (`RowReveal`).
- `Sources/PeepingTom/`: the menu bar app (AppKit status item with a SwiftUI popover). Keep it thin. `Theme.swift` holds every colour and font (colours resolve from the chosen light or dark palette by appearance); `Updater.swift` the in-app update, through Sparkle, the only dependency; `Icons.swift` the Dial icons, drawn from the frames' SVG paths; `AppearanceView.swift` the Appearance page (the popover alone takes its Light or Dark override, never the status item); `ReadingRoom.swift` the scene, by day in light and by night in dark; `Fonts/` the bundled OFL fonts.
- `Sources/PeepingTom/SceneArt/scene.json`: the reading-room art as colour-role grids, day keys plus a `night` key, generated from the approved Doop frames by the maintainer's local script `dev/designs/build-spec/scene-art.cjs` (not in the repository; needs Chrome; run it with no argument). Never edit or draw it by hand; regenerate it, or without the script, open an issue for art changes. The night drawing follows `dev/designs/build-spec/night-scene.md` (local too).
- `docs/screenshots/`: the README's screenshots, copied from `--snapshot` output: `schedule.png` as `schedule-indigo-light.png`, `night-indigo-tom-schedule.png` as `schedule-indigo-dark.png`, `palette-indigo-day-running-job.png` as `job-details-indigo-light.png`, `appearance-light.png` as `appearance.png`, all four in Indigo (Flavia's choice for the README). The product page also uses `appearance-dark.png`, in Press dark as on the approved page. The README shows them framed in the product page's day and night panels, in `docs/readme/`, made by `scripts/readme-images.sh` (needs Google Chrome). Regenerate both after a visible change.
- `docs/index.html`: the product page, built from the approved Doop frames Launch desktop v3 and mobile v3 (one responsive page). Plain HTML and CSS with no scripts; it uses `docs/icon.svg` (its PNG fallbacks `icon-64.png` and `apple-touch-icon.png` come from `scripts/favicons.sh`, which needs Google Chrome), `docs/screenshots/` and copies of the bundled fonts in `docs/fonts/`. Meant for GitHub Pages from `docs/` once the repo is public.
- `Sources/ptom/`: a command-line listing used to check the core against the real machine.
- `Tests/PeepingTomCoreTests/` and `Tests/PeepingTomTests/` (the app's model): Swift Testing.
- `scripts/check.sh`: checks that the product page's Download link names the version in `Info.plist`, then lint, build and test. `.github/workflows/check.yml` runs it on pull requests and pushes to `main`, and only while the repository is public (macOS runners are free only then). `scripts/bundle.sh`: builds `build/PeepingTom.app` (universal with `--universal`), ad-hoc signed unless `PEEPING_TOM_SIGN_IDENTITY` names a certificate. `scripts/release.sh`: the signed, notarized disk image, its checksum and `appcast.xml`, the feed installed copies read from the latest release (`docs/releasing.md`).
- `Resources/`: `Info.plist` and the app icon. `AppIcon.svg` is the approved drawing (Doop PaperPeek) as an 832 px tile with a 96 px margin in 1024 (close to Apple's 824/100, so each unit is whole pixels); `scripts/app-icon.sh` renders it into the committed `AppIcon.icns` (needs Google Chrome). Never redraw the icon by hand.

## Rules

- **Read-only.** Never create, edit, load, unload, start or stop a job. Revealing a file in Finder or opening a log is fine. The app writes outside its preferences only when the user asks: its own login item (`LoginItem`, `SMAppService.mainApp`), from the Open at login switch in Settings, off by default, and an update to itself (`Updater`, Sparkle), from Check for updates.
- **No network connection except from Check for updates**, which the user clicks, and then only to GitHub. No automatic checks: `SUEnableAutomaticChecks` and `SUAllowsAutomaticUpdates` stay false in `Info.plist`, and Sparkle isn't started before the first click.
- **No Xcode.** Only the Command Line Tools are installed: SwiftPM only, no asset catalogs, no `xcodebuild`.
- **Test fixtures are synthetic** (`com.example.*`). Never put real labels or paths from Flavia's Mac in tests, docs, screenshots or designs: the repo is meant to go public.
- **Semantics come from the man pages** (`man launchd.plist`, `man 5 crontab`): a missing calendar key is a wildcard, Weekday 0 and 7 are Sunday, Day and Weekday both set means either matches (in cron, both must match when one of the two fields starts with `*`, as Vixie cron does). Dates are always Gregorian, whatever the user's calendar.
- **`launchctl print` output is undocumented**: parsers skip lines they don't recognize.
- Swift style: `swift format` with `.swift-format` (4 spaces, 120 columns); DocC comments (`- Parameters:`, `- Returns:`) on public API; times follow the Mac's 12- or 24-hour setting (`ClockStyle`), and snapshots pin 24-hour except the `-12-hour` ones.
- No paid service and no hosted CI beyond `.github/workflows/check.yml` without Flavia's yes (the maintainer tracks these in the local `dev/HUMAN.md`).
- Git: branch, pull request, Flavia merges. No attribution trailers in commits or pull requests.

## Known issues

- The Command Line Tools have no SwiftUI macro plugin, so `@State` (a macro in the current SDK) doesn't compile. Use the wrapper type as a plain property instead: `private let isHovered = State(initialValue: false)`, then `isHovered.wrappedValue`. `@Bindable`, `@FocusState` and `@Environment` work.

- With only the Command Line Tools, an incremental `swift test` fails with "plugin for module 'TestingMacros' not found". `scripts/check.sh` passes the plugin folder explicitly (`-Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing`); use it, or that flag, instead of a bare `swift test`.
