<p align="center">
  <img src="docs/icon.svg" width="104" alt="">
</p>

<h1 align="center">Peeping Tom</h1>

<p align="center"><em>See what runs in the background on your Mac.</em></p>

<p align="center">
  <a href="https://github.com/flaviaouyang/peeping-tom/releases/latest"><b>Download for Mac</b></a>
  &nbsp;·&nbsp; <a href="https://flaviaouyang.github.io/peeping-tom/">Website</a>
  &nbsp;·&nbsp; macOS 15 or later &nbsp;·&nbsp; <a href="LICENSE">MIT licence</a>
</p>

Peeping Tom is a macOS menu bar app that shows what your Mac runs in the background and when: launchd agents and daemons, and cron jobs, listed in the order they fire next.

It only looks. It never creates, edits, loads, unloads, starts or stops a job.

<p align="center">
  <img src="docs/readme/schedule.png" width="880" alt="The schedule in Indigo, by day and by night: the reading-room scene above a search field and the jobs that run next, with each job's time, where it comes from and its state">
  <img src="docs/readme/details.png" width="880" alt="Details of a running job (next run, status and process ID, schedule, command, definition file and log) and the Appearance page with System, Light or Dark and three light and three dark palettes">
</p>

<p align="center"><sub>Invented jobs (<code>com.example.*</code>), rendered by the app's snapshot mode.</sub></p>

## Features

- A schedule of what runs next, with each job's time, how soon it runs, where it comes from when that's known (its app, its project folder or your crontab) and its state (running, exit code, off, not loaded). Jobs that don't run on the clock are grouped by how they start: on an interval, always on, at login or boot, or on events. Jobs that are off come last.
- Job details: next and following runs, status and process ID, the schedule in plain English and as written in the plist or crontab, the command, the definition file and the job's logs. From there you can reveal the file in Finder, open a log in Console, open Activity Monitor when a job is running, and copy a path or process ID.
- Search by name, label or command.
- Hide a job you don't want to see, or a whole section, with the eye on its row or heading. The end of the schedule says how many jobs are hidden; Show hidden lists the hidden jobs and sections there, each with an eye that puts it back. Hiding changes only the list: the job still runs.
- Light and dark appearance, following macOS or set by hand, with three palettes for each: Indigo, Press and Pine.
- A small pixel-art reading room at the top of the popover. Pick who sits in it (Tom, the Academic, the Homebody or the Neighbour) and what they're doing. In the dark appearance it's night and the lamp is lit.
- Keyboard shortcuts for search, refresh, moving between jobs, opening one, Settings, going back and quitting. You can change each one in Settings.
- A popover you can resize by dragging its corner; it remembers the size.
- Open at login, off until you turn it on in Settings.

Jobs are read when you open the popover and once a minute while it stays open.

## What it reads

- Launch agents and daemons: `~/Library/LaunchAgents`, `/Library/LaunchAgents`, `/Library/LaunchDaemons`, and Apple's own under `/System/Library` (not shown unless you turn on Show Apple's jobs in Settings).
- Your crontab (`crontab -l`).
- Live state from `launchctl list`, `launchctl print system` and `launchctl print-disabled`. `launchctl list` sees only your logged-in GUI session, so the command-line listing (`ptom`, below) run over SSH shows every agent as not loaded.

Calendar jobs (`StartCalendarInterval`, cron) get exact next-run times. Interval jobs (`StartInterval`) count from when launchd loaded them, which macOS doesn't report, so they show how often they run, without a clock time.

Login items and background items registered with the Background Task Management database need `sudo sfltool dumpbtm` to read and aren't covered.

## Requirements

macOS 15 or later, on Apple silicon or Intel; tested on macOS 27 on Apple silicon. Building needs the Swift 6 toolchain; the Xcode Command Line Tools are enough.

## Install

Download `PeepingTom-<version>.dmg` from the [latest release](https://github.com/flaviaouyang/peeping-tom/releases/latest), open it and drag Peeping Tom to Applications. The app is signed with a Developer ID and notarized by Apple. It lives in the menu bar and has no Dock icon.

To check the download, save the release's `.sha256` file in the same folder and run, from that folder, `shasum -a 256 -c PeepingTom-<version>.dmg.sha256`. It should print `OK`.

## Updates

Settings shows the installed version. Click Check for updates there and Peeping Tom asks GitHub whether there is a newer one, shows what changed and, if you agree, installs it and reopens. It never checks on its own. A copy opened straight from the disk image can't update itself, so there the button opens the latest release in your browser. To hear about new versions, watch the repository on GitHub for releases only (Watch, then Custom, then Releases). Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## Build from source

```sh
git clone https://github.com/flaviaouyang/peeping-tom.git
cd peeping-tom
./scripts/bundle.sh           # builds build/PeepingTom.app, signed ad hoc (--universal builds for Apple silicon and Intel)
open build/PeepingTom.app
```

To keep it, move `build/PeepingTom.app` to `/Applications`.

Other commands:

```sh
./scripts/check.sh            # swift format lint, build, tests
swift run ptom                # command-line listing of the next 24 hours (--hours N, --all)
swift run PeepingTom --snapshot /tmp/peeping-tom   # renders every screen with invented jobs to PNG files
```

Maintainers: [docs/releasing.md](docs/releasing.md) describes how a release is built, notarized and published.

## Privacy

Peeping Tom sends no telemetry and connects to the internet only when you click Check for updates, and then only to GitHub. It runs `launchctl` and `crontab -l`, reads job definitions from the folders above, and checks whether each job's log files are there without reading them. To name the project a job comes from, it checks whether the folders holding what the job runs are git repositories. It never does either check in Desktop, Documents, Downloads or iCloud Drive, which macOS guards with a privacy prompt: logs there are offered unchecked, and a project there isn't named. It saves only its own settings, such as palettes, shortcuts and which jobs you've hidden, in its macOS preferences. It adds itself to your login items only if you turn on Open at login.

## Credits

[Sparkle](https://sparkle-project.org) installs the updates. It is under the MIT licence, and the few parts it bundles are under similar permissive licences. All of their texts are inside the app, in `Contents/Resources/Sparkle-LICENSE.txt`.

[zstd](https://github.com/facebook/zstd) by Meta decompresses what the app reads from Claude Desktop's cache. It is under the BSD licence, whose text is inside the app, in `Contents/Resources/zstd-LICENSE.txt`.

The app bundles two typefaces under the SIL Open Font License 1.1, with their licence texts in `Sources/PeepingTom/Fonts`:

- [Cormorant Garamond](https://github.com/CatharsisFonts/Cormorant) by the Cormorant Project Authors
- [IBM Plex Mono](https://github.com/IBM/plex) by IBM Corp.

## Licence

MIT. See [LICENSE](LICENSE). The bundled fonts, Sparkle and zstd keep their own licences (see Credits).
