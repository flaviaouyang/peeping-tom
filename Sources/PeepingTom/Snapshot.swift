import AppKit
import PeepingTomCore
import SwiftUI

/// Renders the popover with invented jobs to PNG files, for checking the UI without a
/// screen and for screenshots that show nothing from this Mac.
@MainActor
enum Snapshot {
    /// Writes `overview.png` and `detail.png` into `directory`.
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
        let model = AppModel(loader: { [] })
        model.show(DemoJobs.all, at: now)
        try render(PopoverView(model: model), to: directory.appending(path: "overview.png"))
        model.selectedJob = model.jobs.first { $0.label == "com.example.nightly-backup" }
        try render(PopoverView(model: model), to: directory.appending(path: "detail.png"))
    }

    private static func render(_ view: some View, to url: URL) throws {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 360, height: 540)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderBack(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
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

/// Invented jobs that cover every group and state.
enum DemoJobs {
    static let all: [Job] = [
        Job(
            label: "com.example.morning-report", source: .userAgent,
            path: "/Users/you/Library/LaunchAgents/com.example.morning-report.plist",
            command: ["/usr/local/bin/report", "--morning"],
            triggers: [.calendar(CalendarSchedule(minutes: [0], hours: [9]))]
        ),
        Job(
            label: "com.example.photo-backup", source: .userAgent,
            command: ["/usr/local/bin/photo-backup"],
            triggers: [.calendar(CalendarSchedule(minutes: [30], hours: [9], weekdays: [1, 2, 3, 4, 5]))]
        ),
        Job(
            label: "com.example.sync-notes", source: .userAgent, command: ["/usr/local/bin/notes-sync"],
            triggers: [.calendar(CalendarSchedule(minutes: [15]))], status: JobStatus(pid: 4211, lastExitStatus: 0)
        ),
        Job(
            label: "com.example.nightly-backup", source: .globalDaemon,
            path: "/Library/LaunchDaemons/com.example.nightly-backup.plist",
            command: ["/usr/local/bin/backup", "--to", "/Volumes/Archive"],
            triggers: [.calendar(CalendarSchedule(minutes: [30], hours: [2]))], status: JobStatus(lastExitStatus: 1),
            logPaths: ["/Library/Logs/nightly-backup.log"]
        ),
        Job(
            label: "crontab line 2", source: .cron,
            command: ["/bin/sh", "-c", "/usr/local/bin/tidy-downloads --older-than 30d"],
            triggers: [.calendar(CalendarSchedule(minutes: [0], hours: [12]))]
        ),
        Job(
            label: "com.example.mail-fetcher", source: .userAgent, command: ["/usr/local/bin/fetch-mail"],
            triggers: [.interval(seconds: 600), .atLoad]
        ),
        Job(
            label: "com.example.updater", source: .globalAgent,
            command: ["/Applications/Example.app/Contents/MacOS/updater"],
            triggers: [.interval(seconds: 3_600)]
        ),
        Job(
            label: "com.example.database", source: .globalDaemon,
            command: ["/usr/local/bin/postgres", "-D", "/usr/local/var/db"],
            triggers: [.atLoad, .keepAlive], status: JobStatus(pid: 812)
        ),
        Job(
            label: "com.example.vpn-helper", source: .globalDaemon, command: ["/usr/local/bin/vpn-helper"],
            triggers: [.keepAlive], isDisabled: true),
        Job(
            label: "com.example.old-report", source: .userAgent, command: ["/usr/local/bin/old-report"],
            triggers: [.calendar(CalendarSchedule(minutes: [0], hours: [7]))], isLoaded: false
        ),
        Job(
            label: "com.example.watch-inbox", source: .userAgent, command: ["/usr/local/bin/sort-inbox"],
            triggers: [.watchPaths(["/Users/you/Inbox"])]
        ),
    ]
}
