import AppKit
import PeepingTomCore
import SwiftUI

/// Renders the popover with invented jobs to PNG files, for checking the UI without a
/// screen and for screenshots that show nothing from this Mac.
@MainActor
enum Snapshot {
    /// Writes one PNG per approved screen and state, plus the scene alone, into `directory`.
    ///
    /// - Parameter directory: Output folder; created if missing.
    /// - Throws: If the folder or a file cannot be written.
    static func write(to directory: URL) throws {
        let missing = Theme.missingFaces
        guard missing.isEmpty else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSLocalizedDescriptionKey: "Fonts not loaded: \(missing)"])
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 8, minute: 52)) ?? Date()
        _ = NSApplication.shared
        // A scratch preferences domain, emptied before and after, so snapshots never read or keep saved choices.
        let suite = "io.github.flaviaouyang.peeping-tom.snapshot"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(loader: { [] }, defaults: defaults, clock: .twentyFourHour)
        // A stand-in login item, so Settings shows its switch without touching the system's.
        model.loginItem = LoginItem(isEnabled: { false }, setEnabled: { _ in })
        // The demo logs aren't on this Mac; show them as there, as the approved frames do.
        model.readableLogs = DemoJobs.logs
        model.show(DemoJobs.all, at: now)
        try render(PopoverView(model: model, sceneMoment: SceneMoment()), to: directory.appending(path: "schedule.png"))
        try render(
            PopoverView(model: model, sceneMoment: SceneMoment(isLit: true, isPeeking: true, cloudStep: 9)),
            to: directory.appending(path: "schedule-peek.png"))
        let twelveHour = AppModel(loader: { [] }, defaults: defaults, clock: .twelveHour)
        twelveHour.readableLogs = DemoJobs.logs
        twelveHour.show(DemoJobs.all, at: now)
        try render(
            PopoverView(model: twelveHour, sceneMoment: SceneMoment()),
            to: directory.appending(path: "schedule-12-hour.png"))
        twelveHour.selectedJob = twelveHour.jobs.first { $0.label == "com.example.sync-notes" }
        try render(PopoverView(model: twelveHour), to: directory.appending(path: "running-job-12-hour.png"))
        try writeMenuBarIcon(to: directory.appending(path: "menubar-icon.png"))
        try render(
            ReadingRoomView(moment: SceneMoment()).background(Theme.ground), to: directory.appending(path: "scene.png"),
            size: CGSize(width: 334, height: 110))
        try writeRowStates(model: model, to: directory)
        try writeStates(model: model, defaults: defaults, to: directory)
        try writeHiding(model: model, to: directory)
        model.searchText = "vpn"
        try render(PopoverView(model: model, sceneMoment: SceneMoment()), to: directory.appending(path: "off.png"))
        model.searchText = ""
        let cronJob = model.jobs.first { $0.source == .cron }
        model.selectedJob = cronJob
        try render(PopoverView(model: model, showsSource: true), to: directory.appending(path: "cron-source.png"))
        let running = model.jobs.first { $0.label == "com.example.sync-notes" }
        model.selectedJob = running
        try render(PopoverView(model: model), to: directory.appending(path: "running-job.png"))
        model.selectedJob = running.map { job in
            var idle = job
            idle.status = JobStatus(lastExitStatus: 0)
            return idle
        }
        try render(PopoverView(model: model), to: directory.appending(path: "idle-job.png"))
        model.selectedJob = nil
        model.screen = .settings
        try render(PopoverView(model: model, sceneMoment: SceneMoment()), to: directory.appending(path: "settings.png"))
        for (name, size) in [("small", CGSize(width: 360, height: 440)), ("large", CGSize(width: 420, height: 720))] {
            model.popoverSize = size
            model.screen = .schedule
            try render(
                PopoverView(model: model, sceneMoment: SceneMoment()),
                to: directory.appending(path: "schedule-\(name).png"), size: size)
            model.screen = .settings
            try render(
                PopoverView(model: model, sceneMoment: SceneMoment()),
                to: directory.appending(path: "settings-\(name).png"), size: size)
        }
        // A popover dragged wide: the pages keep their content in a centred column.
        let wide = CGSize(width: 1200, height: 720)
        model.popoverSize = wide
        for screen in [AppModel.Screen.settings, .appearance, .shortcuts] {
            model.screen = screen
            try render(
                PopoverView(model: model, sceneMoment: SceneMoment()),
                to: directory.appending(path: "\(screen)-wide.png"), size: wide)
        }
        model.screen = .settings
        model.popoverSize = PopoverSizing.initial
        try writePalettes(model: model, running: running, to: directory)
        try writeAppearance(model: model, to: directory)
        try writeNight(model: model, to: directory)
        try writeShortcuts(model: model, to: directory)
    }

    /// Writes hiding: the eye on a row under the pointer, on one picked with the keys and on a section heading; the
    /// footer's undo line; the end of the schedule with the Hidden list closed, open and open by night; a search
    /// that only hidden jobs match; everything hidden; and a job's details with Hide and with Put back.
    private static func writeHiding(model: AppModel, to directory: URL) throws {
        func shot(_ name: String, dark: Bool = false, prepare: @escaping () -> Void = {}) throws {
            try render(
                PopoverView(model: model, sceneMoment: SceneMoment()),
                to: directory.appending(path: "hiding-\(name).png"),
                appearance: NSAppearance(named: dark ? .darkAqua : .aqua), after: prepare)
        }
        func job(_ label: String) -> Job? { model.jobs.first { $0.label == label } }
        defer {
            for job in model.jobs { model.putBack(job) }
            for section in JobSection.allCases { model.putBack(section) }
            model.showsHidden = false
            model.pointedSection = nil
            model.selectedJob = nil
            model.searchText = ""
            model.rowFocus = RowFocus()
        }
        guard let syncNotes = job("com.example.sync-notes"), let backup = job("com.example.nightly-backup") else {
            return
        }
        var hovered = RowFocus()
        hovered.hover(syncNotes.id, pointerAt: .zero)
        try shot("row-hover") { model.rowFocus = hovered }
        model.rowFocus = RowFocus()
        model.perform(.next)
        try shot("row-next-focus")
        model.perform(.next)
        try shot("row-focus")
        model.rowFocus = RowFocus()
        model.selectedJob = syncNotes
        try shot("details")
        model.hide(syncNotes)
        try shot("just-hidden")
        model.hide(backup)
        model.hide(.onEvents)
        model.pointedSection = .interval
        try shot("section-hover")
        model.pointedSection = nil
        model.lastHidden = nil
        // Tall enough to show the end of the schedule; opened after the first layout, as a click does, so the
        // list scrolls to its end.
        model.popoverSize = CGSize(width: 360, height: 840)
        for (name, opens, appearance) in [
            ("closed", false, NSAppearance.Name.aqua), ("open", true, .aqua), ("open-dark", true, .darkAqua),
        ] {
            model.showsHidden = false
            try render(
                PopoverView(model: model, sceneMoment: SceneMoment()),
                to: directory.appending(path: "hiding-\(name).png"), size: model.popoverSize,
                appearance: NSAppearance(named: appearance)
            ) {
                model.showsHidden = opens
            }
        }
        model.popoverSize = PopoverSizing.initial
        model.selectedJob = syncNotes
        try shot("details-hidden")
        model.selectedJob = nil
        model.showsHidden = false
        model.searchText = "sync"
        try shot("no-matches")
        model.showsHidden = true
        try shot("search-open")
        model.searchText = ""
        model.showsHidden = false
        for section in JobSection.allCases { model.hide(section) }
        model.lastHidden = nil
        try shot("everything")
    }

    /// Writes the shortcuts page in each approved state: as it opens, recording Refresh, keys in use, keys that
    /// need a modifier, the same refusal at night, and a saved shortcut.
    private static func writeShortcuts(model: AppModel, to directory: URL) throws {
        defer {
            model.restoreDefaultShortcuts()
            model.recordingAction = nil
            model.screen = .schedule
        }
        model.screen = .shortcuts
        try render(PopoverView(model: model), to: directory.appending(path: "shortcuts.png"))
        model.recordingAction = .refresh
        try render(PopoverView(model: model), to: directory.appending(path: "shortcuts-record.png"))
        _ = model.handle(KeyCombo(.character("f"), .command))
        try render(PopoverView(model: model), to: directory.appending(path: "shortcuts-in-use.png"))
        _ = model.handle(KeyCombo(.character("r")))
        try render(PopoverView(model: model), to: directory.appending(path: "shortcuts-modifier.png"))
        try render(
            PopoverView(model: model), to: directory.appending(path: "shortcuts-modifier-dark.png"),
            appearance: NSAppearance(named: .darkAqua))
        _ = model.handle(KeyCombo(.character("r"), [.shift, .command]))
        try render(PopoverView(model: model), to: directory.appending(path: "shortcuts-saved.png"))
    }

    /// Writes the schedule with a row under the pointer, with and without its source (also by night), then with rows picked with
    /// the arrow keys: the next job, a running job, and one that had to scroll into view in the smallest popover,
    /// before and after the list is rebuilt; last, a source too long for either side of its row.
    private static func writeRowStates(model: AppModel, to directory: URL) throws {
        let syncNotes = model.jobs.first { $0.label == "com.example.sync-notes" }?.id
        var hovered = RowFocus()
        hovered.hover(syncNotes, pointerAt: .zero)
        // Hovered once the list is laid out, since its first layout counts as a scroll, which dismisses hover.
        let dark = NSAppearance(named: .darkAqua)
        for (name, showsSource, appearance) in [
            ("hover.png", false, NSAppearance(named: .aqua)), ("hover-source.png", true, NSAppearance(named: .aqua)),
            ("hover-source-night.png", true, dark),
        ] {
            try render(
                PopoverView(model: model, sceneMoment: SceneMoment()), to: directory.appending(path: name),
                appearance: appearance
            ) {
                model.rowFocus = hovered
                if showsSource { model.sourceTipJobID = syncNotes }
            }
        }
        for name in ["focus-next.png", "focus-running.png"] {
            model.perform(.next)
            try render(PopoverView(model: model, sceneMoment: SceneMoment()), to: directory.appending(path: name))
        }
        try render(
            PopoverView(model: model, sceneMoment: SceneMoment()),
            to: directory.appending(path: "focus-running-night.png"),
            appearance: dark)
        model.popoverSize = CGSize(width: 360, height: 440)
        try render(
            PopoverView(model: model, sceneMoment: SceneMoment()), to: directory.appending(path: "focus-scrolled.png"),
            size: model.popoverSize
        ) {
            for _ in 0..<4 { model.perform(.next) }
        }
        // A fresh list starts at the top, as on coming back from a job; the picked row must show again.
        try render(
            PopoverView(model: model, sceneMoment: SceneMoment()), to: directory.appending(path: "focus-return.png"),
            size: model.popoverSize)
        try writeLongSource(model: model, to: directory)
        model.popoverSize = PopoverSizing.initial
        model.rowFocus = RowFocus()
    }

    /// Writes the schedule empty, with only Apple's jobs, without search matches and before its first scan, then Sync notes failed,
    /// disabled, not loaded and running, each with its source hidden and shown, and the details of jobs off, on an
    /// interval and untimed; the empty schedule and the failed and not loaded details by night too.
    private static func writeStates(model: AppModel, defaults: UserDefaults, to directory: URL) throws {
        let dark = NSAppearance(named: .darkAqua)
        let empty = AppModel(loader: { [] }, defaults: defaults, clock: .twentyFourHour)
        empty.show([], at: model.now)
        for (name, appearance) in [("state-empty.png", NSAppearance(named: .aqua)), ("state-empty-dark.png", dark)] {
            try render(
                PopoverView(model: empty, sceneMoment: SceneMoment()), to: directory.appending(path: name),
                appearance: appearance)
        }
        // Only Apple's jobs, which the filter hides by default.
        empty.show([Job(label: "com.example.apple-only", source: .systemAgent, triggers: [.atLoad])], at: model.now)
        try render(
            PopoverView(model: empty, sceneMoment: SceneMoment()), to: directory.appending(path: "state-only-apple.png")
        )
        model.searchText = "billing"
        try render(
            PopoverView(model: model, sceneMoment: SceneMoment()), to: directory.appending(path: "state-no-matches.png")
        )
        model.searchText = ""
        // A scan held open until the render is done.
        let gate = DispatchSemaphore(value: 0)
        let loading = AppModel(
            loader: {
                gate.wait()
                return []
            }, defaults: defaults, now: model.now, clock: .twentyFourHour)
        loading.reload()
        try render(
            PopoverView(model: loading, sceneMoment: SceneMoment()), to: directory.appending(path: "state-loading.png"))
        gate.signal()
        try writeJobStates(model: model, to: directory)
    }

    /// Writes the job states of ``writeStates(model:defaults:to:)``.
    private static func writeJobStates(model: AppModel, to directory: URL) throws {
        guard let syncNotes = model.jobs.first(where: { $0.label == "com.example.sync-notes" }) else { return }
        let dark = NSAppearance(named: .darkAqua)
        func variant(_ change: (inout Job) -> Void) -> Job {
            var job = syncNotes
            change(&job)
            return job
        }
        let states: [(name: String, job: Job, logIsThere: Bool, isDarkToo: Bool)] = [
            ("running", syncNotes, true, false),
            ("failed", variant { $0.status = JobStatus(lastExitStatus: 1) }, true, true),
            (
                "disabled",
                variant {
                    $0.isDisabled = true
                    $0.status = nil
                }, true, false
            ),
            (
                "unloaded",
                variant {
                    $0.isLoaded = false
                    $0.status = nil
                }, false, true
            ),
        ]
        defer {
            model.readableLogs = DemoJobs.logs
            model.selectedJob = nil
        }
        for state in states {
            model.selectedJob = state.job
            model.readableLogs = state.logIsThere ? DemoJobs.logs : []
            for showsSource in [false, true] {
                try render(
                    PopoverView(model: model, showsSource: showsSource),
                    to: directory.appending(path: "state-\(state.name)\(showsSource ? "-source" : "").png"))
            }
            if state.isDarkToo {
                try render(
                    PopoverView(model: model), to: directory.appending(path: "state-\(state.name)-dark.png"),
                    appearance: dark)
            }
        }
        model.readableLogs = DemoJobs.logs
        for (name, label) in [
            ("off-interval", "com.example.mail-fetcher"), ("off-untimed", "com.example.vpn-helper"),
            ("interval", "com.example.updater"), ("always-on", "com.example.database"),
            ("on-events", "com.example.watch-inbox"),
        ] {
            model.selectedJob = model.jobs.first { $0.label == label }
            try render(PopoverView(model: model), to: directory.appending(path: "state-\(name).png"))
        }
        try writeGroups(model: model, to: directory)
    }

    /// Writes the groups the demo jobs leave out, Later and At login or boot, beside the other untimed and off
    /// groups, and the details of a job in each.
    private static func writeGroups(model: AppModel, to directory: URL) throws {
        let home = NSHomeDirectory()
        let weekly = Job(
            label: "com.example.weekly-review", source: .userAgent,
            path: "\(home)/Library/LaunchAgents/com.example.weekly-review.plist",
            command: ["/usr/local/bin/weekly-review"],
            triggers: [.calendar(CalendarSchedule(minutes: [30], hours: [8], weekdays: [1]))],
            status: JobStatus(lastExitStatus: 0),
            triggerSource: "StartCalendarInterval · Weekday = 1, Hour = 8, Minute = 30",
            origin: "a-project-folder-with-quite-a-long-name")
        let atLogin = Job(
            label: "com.example.mount-shares", source: .userAgent,
            path: "\(home)/Library/LaunchAgents/com.example.mount-shares.plist",
            command: ["/usr/local/bin/mount-shares"], triggers: [.atLoad], status: JobStatus(lastExitStatus: 0),
            triggerSource: "RunAtLoad = true", origin: "home-server")
        let others = ["com.example.database", "com.example.watch-inbox", "com.example.mail-fetcher"]
        let now = model.now
        model.show([weekly, atLogin] + DemoJobs.all.filter { others.contains($0.label) }, at: now)
        model.selectedJob = nil
        defer {
            model.show(DemoJobs.all, at: now)
            model.selectedJob = nil
        }
        // Tall enough to show every group.
        model.popoverSize = CGSize(width: 360, height: 800)
        try render(
            PopoverView(model: model, sceneMoment: SceneMoment()), to: directory.appending(path: "state-groups.png"),
            size: model.popoverSize)
        model.popoverSize = PopoverSizing.initial
        for (name, job) in [("later", weekly), ("at-login", atLogin)] {
            model.selectedJob = job
            try render(PopoverView(model: model), to: directory.appending(path: "state-\(name).png"))
        }
    }

    /// Writes a source too long for the room above or below its row, which must be cut to fit inside the list.
    private static func writeLongSource(model: AppModel, to directory: URL) throws {
        let entries = (0..<24).map { "Hour = \($0), Minute = 30" }.joined(separator: "; ")
        let jobs = DemoJobs.all.map { job in
            var long = job
            if job.label == "com.example.nightly-backup" { long.triggerSource = "StartCalendarInterval · \(entries)" }
            return long
        }
        let now = model.now
        model.show(jobs, at: now)
        defer { model.show(DemoJobs.all, at: now) }
        let id = jobs.first { $0.label == "com.example.nightly-backup" }?.id
        var hovered = RowFocus()
        hovered.hover(id, pointerAt: .zero)
        try render(
            PopoverView(model: model, sceneMoment: SceneMoment()),
            to: directory.appending(path: "hover-long-source.png"),
            size: model.popoverSize
        ) {
            model.rowFocus = hovered
            model.sourceTipJobID = id
        }
    }

    /// Writes the schedule and the running job in each of the six palettes, in the appearance each is for.
    private static func writePalettes(model: AppModel, running: Job?, to directory: URL) throws {
        defer { Theme.palettes.choice = PaletteChoice() }
        for id in PaletteID.allCases {
            if id.isNight {
                Theme.palettes.choice.dark = id
            } else {
                Theme.palettes.choice.light = id
            }
            let appearance = NSAppearance(named: id.isNight ? .darkAqua : .aqua)
            model.screen = .schedule
            model.selectedJob = nil
            try render(
                PopoverView(model: model, sceneMoment: SceneMoment()),
                to: directory.appending(path: "palette-\(id.rawValue)-schedule.png"), appearance: appearance)
            model.selectedJob = running
            try render(
                PopoverView(model: model), to: directory.appending(path: "palette-\(id.rawValue)-running-job.png"),
                appearance: appearance)
        }
        model.selectedJob = nil
    }

    /// Writes Settings in the dark appearance, and the Appearance page with macOS light, with macOS dark, and
    /// overriding it.
    private static func writeAppearance(model: AppModel, to directory: URL) throws {
        let (light, dark) = (NSAppearance(named: .aqua), NSAppearance(named: .darkAqua))
        model.screen = .settings
        try render(
            PopoverView(model: model, sceneMoment: SceneMoment()), to: directory.appending(path: "settings-dark.png"),
            appearance: dark)
        model.screen = .appearance
        try render(PopoverView(model: model), to: directory.appending(path: "appearance-light.png"), appearance: light)
        try render(PopoverView(model: model), to: directory.appending(path: "appearance-dark.png"), appearance: dark)
        model.appearance.mode = .dark
        try render(
            PopoverView(model: model), to: directory.appending(path: "appearance-override-dark.png"), appearance: dark)
        model.appearance = AppearancePreferences()
        model.screen = .schedule
    }

    /// Writes the night scene in each dark palette for Tom and the Academic: the schedule while reading, and the
    /// scene alone looking up at the lit window.
    private static func writeNight(model: AppModel, to directory: URL) throws {
        defer {
            Theme.palettes.choice = PaletteChoice()
            model.character = .tom
        }
        let dark = NSAppearance(named: .darkAqua)
        for id in PaletteID.all(isNight: true) {
            Theme.palettes.choice.dark = id
            for character in [SceneCharacter.tom, .academic] {
                model.character = character
                let name = "night-\(id.name.lowercased())-\(character.rawValue)"
                try render(
                    PopoverView(model: model, sceneMoment: SceneMoment()),
                    to: directory.appending(path: "\(name)-schedule.png"), appearance: dark)
                try render(
                    ReadingRoomView(
                        character: character, moment: SceneMoment(isLit: true, isPeeking: true, cloudStep: 9)),
                    to: directory.appending(path: "\(name)-peek.png"), size: CGSize(width: 334, height: 110),
                    appearance: dark)
            }
        }
    }

    /// Writes the menu bar icon at four times its size, black on white as a light menu bar tints it.
    private static func writeMenuBarIcon(to url: URL) throws {
        let image = DialIcon.tom.templateImage(description: "Peeping Tom")
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(image.size.width * 4), pixelsHigh: Int(image.size.height * 4),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0)
        else { throw CocoaError(.fileWriteUnknown) }
        bitmap.size = image.size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.white.setFill()
        NSRect(origin: .zero, size: image.size).fill()
        image.draw(in: NSRect(origin: .zero, size: image.size))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url)
    }

    /// Draws a view offscreen and writes it as a PNG.
    ///
    /// - Parameters:
    ///   - view: The view.
    ///   - url: The file to write.
    ///   - size: The view's size in points.
    ///   - appearance: Light or dark; light unless given, whatever this Mac uses.
    ///   - change: Run once the view is on screen, for what only reacts to a change, such as scrolling.
    private static func render(
        _ view: some View, to url: URL, size: CGSize = CGSize(width: 360, height: 540),
        appearance: NSAppearance? = NSAppearance(named: .aqua), after change: (() -> Void)? = nil
    ) throws {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderBack(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        if let change {
            change()
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        window.orderOut(nil)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url)
    }
}

/// Invented jobs that cover every group and state; the first six match the approved v3 frames.
enum DemoJobs {
    /// This Mac's home folder, which details show as `~`, so demo paths read as the approved frames do. Sources and
    /// watched paths, shown as written, stay invented.
    private static let home = NSHomeDirectory()

    /// Every demo job's logs, which snapshots show as present unless a state says otherwise.
    static var logs: Set<String> { Set(all.flatMap(\.logPaths)) }

    static let all: [Job] = [
        Job(
            label: "crontab line 1", source: .cron, command: ["/bin/sh", "-c", "/usr/local/bin/morning-report"],
            triggers: [.calendar(CalendarSchedule(minutes: [0], hours: [9]))],
            triggerSource: "0 9 * * * /usr/local/bin/morning-report", origin: "crontab"
        ),
        Job(
            label: "com.example.sync-notes", source: .userAgent,
            path: "\(home)/Library/LaunchAgents/com.example.sync-notes.plist",
            command: ["/usr/local/bin/notesync", "--quiet", "\(home)/Notes"],
            triggers: [.calendar(CalendarSchedule(minutes: [15])), .atLoad],
            status: JobStatus(pid: 4182, lastExitStatus: 0),
            logPaths: ["\(home)/Library/Logs/notesync.log"],
            triggerSource: "StartCalendarInterval · Minute = 15; RunAtLoad = true", origin: "Quillnest"
        ),
        Job(
            label: "com.example.photo-library-backup", source: .userAgent,
            path: "\(home)/Library/LaunchAgents/com.example.photo-library-backup.plist",
            command: ["/usr/local/bin/photo-backup"],
            triggers: [.calendar(CalendarSchedule(minutes: [30], hours: [9]))],
            triggerSource: "StartCalendarInterval · Hour = 9, Minute = 30", origin: "photo-archive"
        ),
        Job(
            label: "crontab line 2", source: .cron, command: ["/bin/sh", "-c", "/usr/local/bin/tidy-downloads"],
            triggers: [.calendar(CalendarSchedule(minutes: [0], hours: [12]))],
            triggerSource: "0 12 * * * /usr/local/bin/tidy-downloads", origin: "crontab"
        ),
        Job(
            label: "com.example.nightly-backup", source: .globalDaemon,
            path: "/Library/LaunchDaemons/com.example.nightly-backup.plist",
            command: ["/usr/local/bin/backup", "--to", "/Volumes/Archive"],
            triggers: [.calendar(CalendarSchedule(minutes: [30], hours: [2]))], status: JobStatus(lastExitStatus: 1),
            logPaths: ["/Library/Logs/nightly-backup.log"],
            triggerSource: "StartCalendarInterval · Hour = 2, Minute = 30"
        ),
        Job(
            label: "com.example.mail-fetcher", source: .userAgent,
            path: "\(home)/Library/LaunchAgents/com.example.mail-fetcher.plist", command: ["/usr/local/bin/fetch-mail"],
            triggers: [.interval(seconds: 600)], isLoaded: false, triggerSource: "StartInterval = 600",
            origin: "Finchpost"
        ),
        Job(
            label: "com.example.updater", source: .globalAgent, path: "/Library/LaunchAgents/com.example.updater.plist",
            command: ["/Applications/Example.app/Contents/MacOS/updater"],
            triggers: [.interval(seconds: 3_600)], triggerSource: "StartInterval = 3600", origin: "Example"
        ),
        Job(
            label: "com.example.database", source: .globalDaemon,
            path: "/Library/LaunchDaemons/com.example.database.plist",
            command: ["/usr/local/bin/postgres", "-D", "/usr/local/var/db"],
            triggers: [.atLoad, .keepAlive], status: JobStatus(pid: 812),
            triggerSource: "RunAtLoad = true; KeepAlive = true"
        ),
        Job(
            label: "com.example.vpn-helper", source: .globalDaemon,
            path: "/Library/LaunchDaemons/com.example.vpn-helper.plist", command: ["/usr/local/bin/vpn-helper"],
            triggers: [.keepAlive], isDisabled: true, triggerSource: "KeepAlive = true"
        ),
        Job(
            label: "com.example.watch-inbox", source: .userAgent,
            path: "\(home)/Library/LaunchAgents/com.example.watch-inbox.plist", command: ["/usr/local/bin/sort-inbox"],
            triggers: [.watchPaths(["/Users/you/Inbox"])], triggerSource: "WatchPaths = /Users/you/Inbox"
        ),
    ]
}
