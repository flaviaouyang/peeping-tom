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
        model.updateInApp = {}
        // The demo logs aren't on this Mac; show them as there, as the approved frames do.
        model.readableLogs = DemoJobs.logs
        model.show(DemoJobs.all, at: now)
        try writeDisk(now: now, calendar: calendar, to: directory)
        try writeUsage(calendar: calendar, to: directory)
        try writeKeepAwake(calendar: calendar, to: directory)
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

    /// Writes the Disk page in every state, light and dark, at the initial, smallest and an enlarged size, with the
    /// end of Settings, where its switch is; then the page on a 12-hour clock.
    private static func writeDisk(now: Date, calendar: Calendar, to directory: URL) throws {
        let suite = "io.github.flaviaouyang.peeping-tom.snapshot-disk"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        // Without a recorder nothing is sampled, even while Disk is on.
        func makeModel(_ clock: ClockStyle) -> AppModel {
            let model = AppModel(loader: { [] }, defaults: defaults, clock: clock)
            model.loginItem = LoginItem(isEnabled: { true }, setEnabled: { _ in })
            model.show(DemoJobs.all, at: now)
            return model
        }
        let model = makeModel(.twentyFourHour)
        func shot(_ name: String, sizes: [(String, CGSize)] = partSizes) throws {
            for (suffix, size) in sizes {
                model.popoverSize = size
                for (tone, appearance) in [("", NSAppearance.Name.aqua), ("-dark", .darkAqua)] {
                    try render(
                        PopoverView(model: model, sceneMoment: SceneMoment(), showsSettingsEnd: true),
                        to: directory.appending(path: "\(name)\(suffix)\(tone).png"), size: size,
                        appearance: NSAppearance(named: appearance))
                }
            }
        }
        model.screen = .disk
        try shot("disk-off")
        model.disk.setOn(true)
        try shot("disk-collecting")
        for (name, day) in DemoDisk.days {
            model.disk.show(.ready(day.summary(at: now)), at: now)
            try shot(name)
        }
        // Tall enough to show every writer.
        try shot("disk-whole-page", sizes: [("", CGSize(width: 360, height: 840))])
        model.disk.show(.unreadable, at: now)
        try shot("disk-unreadable")
        model.disk.show(.ready(DemoDisk.quiet.summary(at: now)), at: now)
        model.screen = .settings
        try shot("settings-disk")
        let twelveHour = makeModel(.twelveHour)
        twelveHour.disk.show(.ready(DemoDisk.spike.summary(at: now)), at: now)
        twelveHour.screen = .disk
        try render(PopoverView(model: twelveHour), to: directory.appending(path: "disk-spike-12-hour.png"))
    }

    /// The sizes the Disk and Usage pages are drawn at, with what each adds to a file's name.
    static let partSizes = [
        ("", PopoverSizing.initial), ("-small", PopoverSizing.minimum), ("-large", CGSize(width: 560, height: 720)),
    ]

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

    /// Writes the schedule with a row under the pointer, by day and by night, then with rows picked with the arrow
    /// keys: the next job, a running job, and one that had to scroll into view in the smallest popover, before and
    /// after the list is rebuilt.
    private static func writeRowStates(model: AppModel, to directory: URL) throws {
        let syncNotes = model.jobs.first { $0.label == "com.example.sync-notes" }?.id
        var hovered = RowFocus()
        hovered.hover(syncNotes, pointerAt: .zero)
        // Hovered once the list is laid out, since its first layout counts as a scroll, which dismisses hover.
        let dark = NSAppearance(named: .darkAqua)
        for (name, appearance) in [("hover.png", NSAppearance(named: .aqua)), ("hover-night.png", dark)] {
            try render(
                PopoverView(model: model, sceneMoment: SceneMoment()), to: directory.appending(path: name),
                appearance: appearance
            ) {
                model.rowFocus = hovered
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
    static func render(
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

/// Invented days of disk writes, with the amounts of the approved frames. The known cause is one the app can find.
struct DemoDisk {
    /// A program's writes in one day.
    private struct Writer {
        let name: String
        /// Gigabytes before the last hour, spread over `hours` as the disk's own writes are.
        let earlier: Double
        /// Gigabytes in the last hour.
        let lastHour: Double
        /// The hours the earlier writes fall in.
        var hours = 0..<23
        /// Minutes into the last hour when its writes there begin.
        var start = 0
    }

    /// Gigabytes the disk took in each hour, oldest first.
    private let hours: [Double]
    private let writers: [Writer]
    private var cause: DiskCause?

    private static let quietHours = [
        2.1, 3.4, 2.8, 1.9, 4.2, 3.1, 2.6, 3.8, 2.2, 1.7, 1.4, 1.1, 0.9, 0.8, 0.7, 0.6, 0.5, 6.4, 3.2, 0.6, 0.5, 0.9,
        1.8, 3.2,
    ]
    private static let quietWriters = [
        Writer(name: "Web browser", earlier: 10.3, lastHour: 0.9),
        Writer(name: "Virtual machine", earlier: 7.8, lastHour: 1.1),
        Writer(name: "Nightly backup", earlier: 7.6, lastHour: 0, hours: 8..<22),
        Writer(name: "Mail fetcher", earlier: 1.9, lastHour: 0.2),
    ]

    static let quiet = DemoDisk(hours: quietHours, writers: quietWriters)
    static let spike = DemoDisk(
        lastHour: 64.2, spike: Writer(name: "com.docker.backend", earlier: 0, lastHour: 61.3, start: 5),
        cause: DiskCause(
            reason: "Docker Desktop prepared its waiting update 14 times; installing it stops this",
            size: 65_800_000_000, source: .log))

    /// Each state with its file name.
    static let days: [(name: String, day: DemoDisk)] = [
        ("disk-quiet", quiet),
        (
            "disk-heavy-day",
            DemoDisk(hours: [58, 61.5, 57] + quietHours.dropFirst(3), writers: quietWriters)
        ),
        (
            "disk-spike-program",
            DemoDisk(lastHour: 9.7, spike: Writer(name: "Sync helper", earlier: 0, lastHour: 6.8, start: 20))
        ),
        (
            "disk-spike-unknown",
            DemoDisk(lastHour: 61.6, spike: Writer(name: "Sync helper", earlier: 0, lastHour: 58.7, start: 15))
        ),
        ("disk-spike", spike),
    ]

    private init(hours: [Double], writers: [Writer], cause: DiskCause? = nil) {
        self.hours = hours
        self.writers = writers
        self.cause = cause
    }

    /// The quiet day with one more program in its last hour.
    private init(lastHour: Double, spike: Writer, cause: DiskCause? = nil) {
        self.init(hours: Self.quietHours.dropLast() + [lastHour], writers: Self.quietWriters + [spike], cause: cause)
    }

    /// Records the day as a reading every five minutes and adds it up as the app does.
    ///
    /// - Parameter now: The time of the last reading.
    /// - Returns: The summary.
    func summary(at now: Date) -> DiskSummary {
        let samplesPerHour = 12
        var history = DiskHistory()
        var disk = 0.0
        var written = [Double](repeating: 0, count: writers.count)
        for index in 0...(hours.count * samplesPerHour) {
            if index > 0 {
                let (hour, step) = (index - 1).quotientAndRemainder(dividingBy: samplesPerHour)
                disk += hours[hour] / Double(samplesPerHour)
                for (place, writer) in writers.enumerated() {
                    if hour == hours.count - 1 {
                        let first = writer.start / 5
                        if step >= first { written[place] += writer.lastHour / Double(samplesPerHour - first) }
                    } else if writer.hours.contains(hour) {
                        let share = hours[hour] / hours[writer.hours].reduce(0, +)
                        written[place] += writer.earlier * share / Double(samplesPerHour)
                    }
                }
            }
            let processes = zip(writers, written).map { writer, amount in
                ProcessWrites(key: writer.name, name: writer.name, bytes: UInt64(amount * 1e9))
            }
            history.add(
                DiskReading(
                    bootSession: "demo", counter: DiskCounter(source: .smart, bytes: UInt64(disk * 1e9)),
                    processes: processes),
                at: now - Double(hours.count * samplesPerHour - index) * 300)
        }
        var causes: [String: DiskCause] = [:]
        for writer in writers { causes[writer.name] = cause }
        return history.judge(at: now, causes: causes).summary
    }
}
