# Changelog

Notable changes to Peeping Tom are listed here. Versions follow [Semantic Versioning](https://semver.org).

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
