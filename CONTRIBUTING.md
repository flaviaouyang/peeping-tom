# Contributing

Open an issue before starting a large change, so we can agree on it first.

## Build and test

You need macOS 15 or later and the Swift 6 toolchain; the Xcode Command Line Tools are enough. The project uses SwiftPM only: no Xcode project or asset catalogs.

```sh
./scripts/check.sh                                 # swift format lint, build, tests
swift run PeepingTom --snapshot /tmp/peeping-tom   # renders every screen with invented jobs to PNG files
```

Run `./scripts/check.sh` before you open a pull request. For UI changes, attach the snapshots that changed.

With only the Command Line Tools:

- Use `./scripts/check.sh` rather than a bare `swift test`; it passes the Swift Testing plugin folder, without which an incremental test build fails with "plugin for module 'TestingMacros' not found".
- The SwiftUI macro plugin is missing, so `@State` doesn't compile. Use the wrapper as a plain property instead: `private let isHovered = State(initialValue: false)`, then `isHovered.wrappedValue`.
- The linker warns that two search paths under `/Library/Developer/CommandLineTools/Developer` aren't found. The warnings are harmless.

## Rules

- The app never touches your jobs: it never creates, edits, loads, unloads, starts or stops one, never stops a process it didn't start, and never spends a limit reset. Revealing a file in Finder or opening a log is fine. It changes things only when asked to: its preferences, its login item (Open at login), an update to itself (Check for updates), Disk's day of samples in `~/Library/Application Support/PeepingTom`, Usage's empty temporary folder and Keep awake's power assertion. Disk, Usage and Keep awake stay off by default.
- The app connects to the internet only when the user clicks Check for updates, and then only to GitHub. Usage runs the vendors' own tools, which go online; the app never reads credentials, token files or keychain items.
- Test fixtures, screenshots and examples use invented jobs (`com.example.*`). Don't commit real labels or paths from your Mac.
- Schedule semantics follow the man pages (`man launchd.plist`, `man 5 crontab`). Dates are always Gregorian.
- `launchctl print` output is undocumented, so parsers skip lines they don't recognize.
- Format with `swift format` and the repository's `.swift-format`. Public API gets DocC comments. Times in the UI follow the Mac's 12- or 24-hour clock setting.
- The reading-room art in `Sources/PeepingTom/SceneArt/scene.json` is generated from design files that aren't published. Treat it as a fixed asset and open an issue for art changes.
- Keep `Sources/PeepingTom` thin; logic that can be tested goes in `Sources/PeepingTomCore` with tests in `Tests/PeepingTomCoreTests`.

By contributing, you agree that your contribution is licensed under the MIT licence in [LICENSE](LICENSE).
