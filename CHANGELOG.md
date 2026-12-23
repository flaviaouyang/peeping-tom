# Changelog

Notable changes to Peeping Tom are listed here. Versions follow [Semantic Versioning](https://semver.org).

## 1.6.0 (2026-12-23)

- You can set how much has to be written before Disk alerts you: by one program in an hour, by the whole disk in an hour, and by the whole disk in 24 hours. The amounts are in Settings, under Disk.
- A cup appears beside Tom in the menu bar while Peeping Tom keeps your Mac awake, and Settings says whether Keep awake is active.
- Keep awake has a switch, Let the display sleep. It is on unless you turn it off, so the display still sleeps as before.
- The footer shows the Refresh shortcut, ⌘R unless you changed it, next to the time of the last update. Clicking it refreshes too.
- Turning Usage off just as a check was due could still run the vendors' tools once. It no longer does.

## 1.5.0 (2026-12-23)

Three new parts, all optional and off until you turn them on. Each works only while Peeping Tom is open.

- Disk shows the last 24 hours of writes to your SSD and the programs that wrote the most, and notifies you when one program or the whole disk writes unusually much. It can name some known causes of Docker's writes.
- Usage shows the limits and limit resets of your Claude, Antigravity and ChatGPT plans, can put the numbers in the menu bar, and notifies you when a limit is nearly used up or a reset is about to expire. It asks each vendor's own installed tool, which goes online with its own sign-in. Peeping Tom never reads your tokens or keychain and never spends a reset.
- Keep awake stops your Mac from sleeping until you turn it off, while apps you choose are open, or on a schedule. The display can still sleep. It never touches your jobs.

## 1.4.0 (2026-12-16)

- You can update from inside the app. Click Check for updates in Settings, and Peeping Tom asks GitHub whether there is a newer version, shows what changed and, if you agree, installs it and reopens. That click is the only time the app connects to the internet.
- The eye that hides a job or section is smaller and fainter. It appears once the pointer has rested on a row or heading for a moment, or at once on a row you pick from the keyboard. It shows at full strength when you point at it.

## 1.3.0 (2026-12-16)

- The schedule's rows use the macOS system font, in larger letters than before. How soon a job runs now has its own column on the right, with the job's state under it, so you can read straight down the list to see what runs when.
- The next job's row no longer has a solid fill, which looked like a selection. It is still at the top of the list.
- Resting the pointer on a row no longer shows the schedule as it's written in the crontab or plist. You can still see it in the job's details, under Show as written.

## 1.2.0 (2026-12-15)

- You can hide a job or a whole section from the schedule. Point at a row, or pick it from the keyboard, and an eye appears that hides it; a section heading shows one when you point at it. A job's details have a Hide button. Hiding changes only the list: the job still runs, and Peeping Tom never touches it. What you hide stays hidden the next time you open the app.
- The end of the schedule says how many jobs are hidden. Click Show hidden to list the hidden jobs and sections there, each with an eye that puts it back. Right after you hide something, the footer names it and offers Undo.

## 1.1.0 (2026-12-15)

- A scheduled job's row now starts with how soon it runs, then says where it comes from when that's known: the app or project folder it runs from, or your crontab. The plain-English schedule has moved from these rows to the job's details, so a long one can't hide that a job runs tomorrow.
- A new menu bar icon: Tom peeping over his newspaper, in place of the stopwatch.

## 1.0.0 (2026-12-14)

The first public release.

- A menu bar schedule of the cron jobs and the launchd agents and daemons on your Mac, in the order they run next, with plain-English schedules and their state: running, exit code, off or not loaded.
- Job details: the next runs, status and process ID, the schedule as written, the command, the definition file and logs. From there you can reveal the file in Finder, open a log in Console, open Activity Monitor for a running job, and copy a path or process ID.
- Search by name, label or command.
- Light and dark appearance with three palettes each, and a pixel-art reading room whose reader and activity you choose.
- Keyboard shortcuts you can change, and a popover you can resize.
- Open at login, off by default.
- Times follow your Mac's 12- or 24-hour clock setting.
- Read-only: it never changes a job, and it makes no network connections.
- Universal app for Apple silicon and Intel, signed with a Developer ID and notarized.
