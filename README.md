<p align="center">
  <img src="docs/icon.svg" width="104" alt="">
</p>

<h1 align="center">Peeping Tom</h1>

<p align="center"><em>Background jobs, SSD writes, AI plan limits and keeping your Mac awake, from the menu bar.</em></p>

<p align="center">
  <a href="https://github.com/flaviaouyang/peeping-tom/releases/latest"><b>Download for Mac</b></a>
  &nbsp;·&nbsp; <a href="https://flaviaouyang.github.io/peeping-tom/">Website</a>
  &nbsp;·&nbsp; macOS 15 or later &nbsp;·&nbsp; <a href="LICENSE">MIT licence</a>
</p>

Peeping Tom is a macOS menu bar app for four things: what runs in the background and when, how much is written to your SSD, how close you are to your AI plan limits, and keeping your Mac awake.

Jobs is on from the start. Disk, Usage and Keep awake are off until you turn them on, and work only while Peeping Tom is open (turn on Open at login in Settings if you want them running all the time). Peeping Tom never touches your jobs: it doesn't create, edit, load, unload, start or stop one.

<p align="center">
  <img src="docs/readme/schedule.png" width="880" alt="The Jobs schedule in Indigo, by day and by night: the Jobs, Disk and Usage tabs and the reading-room scene above a search field and the jobs that run next">
  <img src="docs/readme/disk-usage.png" width="880" alt="The Disk page showing a 64.2 GB hourly write spike with its likely cause, hour-by-hour chart and top writers, alongside the Usage page showing Claude, Antigravity and ChatGPT plan limits, limit resets and tokens">
  <img src="docs/readme/details.png" width="880" alt="Details of a running job (next run, status and process ID, schedule, command, definition file and log) alongside the Keep awake section in Settings">
</p>

<p align="center"><sub>Invented data (<code>com.example.*</code>), rendered by the app's snapshot mode.</sub></p>

## What it covers

### Jobs

- Lists launchd agents, launchd daemons and cron jobs in the order they run next, with each job's time, how soon it runs, where it comes from when known (its app, its git project folder or your crontab) and its state (running, exit code, off, not loaded). Untimed jobs are grouped by how they start: on an interval, always on, at login or boot, or on events. Jobs that are off come last.
- Opens full details for any job: next and following runs, status and process ID, the schedule in plain English and as written in the plist or crontab, the command, the definition file and the job's logs. From there you can reveal the file in Finder, open a log in Console, open Activity Monitor when a job is running, and copy a path or process ID.
- Searches by name, label or command, and hides a job or a whole section from the list with the eye on its row, heading or details bar. Hidden items sit under Show hidden at the end of the schedule (with Undo in the footer right after hiding); the jobs themselves still run.
- Refreshes when you open the popover, once a minute while it stays open, and when you press ⌘R or click the time in the footer.

### Disk

- Tracks writes to your startup SSD over the last 24 hours, hour by hour, and lists the top writing programs, checking every 5 minutes while on.
- Sends a notification, at most once a day for each, when one program writes 5 GB in an hour, or the disk takes 50 GB in an hour or 200 GB in 24 hours. You can change all three amounts in Settings.
- Names known causes of Docker's writes when a Docker process reaches the one-program amount: Docker Desktop preparing a waiting update, or images and build cache Docker added.
- Counts programs owned by other users, root's included, in the disk's total (shown under Not named), because macOS restricts per-process I/O counts to your own account.

### Usage

- Shows session and weekly limits and reset times for your Claude, Antigravity and ChatGPT plans, limit resets left on Claude and ChatGPT, and Today, Yesterday and Last 30 days token counts on ChatGPT. Checks every 5 minutes while on, and when you open the popover if the last check is at least a minute old.
- Asks each vendor's own command-line tool (Claude Code, `agy`, Codex), which must be installed and signed in. Any vendor can be turned off in Settings.
- Can show each enabled vendor's fullest short and weekly percentages in the menu bar.
- Sends a notification, at most once per window or reset, when a limit reaches 90% used or a usable limit reset expires within 3 days.

### Keep awake

- Stops your Mac from sleeping on its own in three ways you can combine: until you turn it off, while apps you choose are open, or on a weekly schedule (an end time earlier than the start finishes the next day; outside the window, your Mac's own sleep settings apply).
- Lives in Settings, with a line in the footer of every tab saying why your Mac is awake and a link to turn off active holds without clearing your chosen apps or schedule.
- Shows a cup beside the menu bar icon while it keeps your Mac awake.
- Lets the display sleep normally, unless you turn off Let the display sleep. It can't wake a sleeping Mac.

### Interface and settings

- Light and dark appearance, following macOS or set by hand, with three palettes for each: Indigo, Press and Pine.
- A pixel-art reading room at the top of the popover: choose who sits in it (Tom, the Academic, the Homebody or the Neighbour) and what they're doing. In dark appearance it is night and the lamp is lit.
- Keyboard shortcuts for search, refresh, moving between jobs, opening one, Settings, going back and quitting, each editable in Settings.
- A resizable popover that remembers its size, and an Open at login switch (off by default).

## What it reads

- **Jobs:** `~/Library/LaunchAgents`, `/Library/LaunchAgents`, `/Library/LaunchDaemons`, Apple's jobs under `/System/Library` (hidden unless you turn on Show Apple's jobs in Settings), your crontab (`crontab -l`), and live state from `launchctl list`, `launchctl print system` and `launchctl print-disabled`. Calendar jobs (`StartCalendarInterval`, cron) get exact next-run times; interval jobs (`StartInterval`) show how often they run, without a clock time, because macOS doesn't report when launchd loaded them. `launchctl list` sees only your logged-in GUI session, so the command-line listing (`ptom`, below) run over SSH shows every agent as not loaded. Login items and background items registered in the Background Task Management database need `sudo sfltool dumpbtm` to read and aren't covered.
- **Disk:** the startup disk's write total from its NVMe SMART log (or else from the macOS storage driver) and the bytes written by each program you're allowed to inspect. If `com.docker.backend` reaches the one-program alert (5 GB in an hour unless you change it), it reads Docker Desktop's log; if Docker's virtual machine does, it asks `docker` for its images and build cache.
- **Usage:** what each vendor's installed tool prints (Claude Code, `agy`, Codex). Claude's limit resets come from the cache Claude Desktop keeps on your Mac; Claude Desktop refreshes them only while its own usage page is open, so they're shown with their date.
- **Keep awake:** which apps are open, and the apps in `/Applications`, `/System/Applications` and `~/Applications` when you open Choose an app.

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
swift run PeepingTom --snapshot /tmp/peeping-tom   # renders every screen with invented data to PNG files
```

Maintainers: [docs/releasing.md](docs/releasing.md) describes how a release is built, notarized and published.

## Privacy

Peeping Tom sends no telemetry. It never changes a job, stops a process it didn't start or spends a limit reset.

**Network.** The app itself connects to the internet only when you click Check for updates, and then only to GitHub. With Usage on, it runs each vendor's own tool, which goes online with the sign-in you already have. Peeping Tom never reads a token, credential or keychain item.

**Jobs and guarded folders.** It runs `launchctl` and `crontab -l`, reads job definitions from the folders above, and checks whether each job's log files exist without reading them. To name the project a job comes from, it checks whether the folders holding what the job runs are git repositories. It never does either check in Desktop, Documents, Downloads or iCloud Drive, which macOS guards with a privacy prompt: logs there are offered unchecked, and projects there aren't named.

**What it saves and changes.** Its settings (palettes, shortcuts, hidden jobs, Disk's alert amounts, Keep awake rules and which usage alerts it has sent) stay in its macOS preferences. It adds itself to your login items only if you turn on Open at login. With Disk on, it keeps 24 hours of samples, with program names and bytes written, in `~/Library/Application Support/PeepingTom`. With Usage on, the vendors' tools run in an empty temporary folder so they see none of your projects. While Keep awake holds your Mac awake, it holds a macOS `PreventUserIdleSystemSleep` power assertion, and `PreventUserIdleDisplaySleep` too if you don't let the display sleep; macOS drops them when the app quits.

## Credits

[Sparkle](https://sparkle-project.org) installs the updates. It is under the MIT licence, and the few parts it bundles are under similar permissive licences. All of their texts are inside the app, in `Contents/Resources/Sparkle-LICENSE.txt`.

[zstd](https://github.com/facebook/zstd) by Meta decompresses what the app reads from Claude Desktop's cache. It is under the BSD licence, whose text is inside the app, in `Contents/Resources/zstd-LICENSE.txt`.

Antigravity's logo comes from [lobe-icons](https://github.com/lobehub/lobe-icons) by LobeHub, under the MIT licence, whose text is inside the app, in `Contents/Resources/Logos/lobe-icons-LICENSE.txt`. The Claude and OpenAI marks are redrawn from [gilbarbara/logos](https://github.com/gilbarbara/logos) (CC0). The vendors' logos are their owners' trademarks, shown only to say whose usage is read.

The app bundles two typefaces under the SIL Open Font License 1.1, with their licence texts in `Sources/PeepingTom/Fonts`:

- [Cormorant Garamond](https://github.com/CatharsisFonts/Cormorant) by the Cormorant Project Authors
- [IBM Plex Mono](https://github.com/IBM/plex) by IBM Corp.

## Licence

MIT. See [LICENSE](LICENSE). The bundled fonts, Sparkle, zstd and the lobe-icons artwork keep their own licences (see Credits).
