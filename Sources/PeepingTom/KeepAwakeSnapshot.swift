import AppKit
import PeepingTomCore
import SwiftUI

extension Snapshot {
    /// Writes Keep awake, light and dark, at the initial, smallest and an enlarged size: the end of Settings with it
    /// off and on, the Choose an app page, and the footer for each reason to stay awake; then the page searched, the
    /// return from it to Settings, and the times on a 12-hour clock.
    static func writeKeepAwake(calendar: Calendar, to directory: URL) throws {
        let suite = "io.github.flaviaouyang.peeping-tom.snapshot-keep-awake"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        // The day of the approved frames, a Tuesday, inside the default schedule.
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 8, minute: 52)) ?? Date()
        // Without a power assertion the Mac is never really kept awake.
        func makeModel(_ clock: ClockStyle) -> AppModel {
            let model = AppModel(
                loader: { [] }, defaults: defaults, clock: clock, systemEvents: DemoApps.Events(),
                appDirectory: DemoApps.Directory(), keepAwakeNow: { now })
            model.loginItem = LoginItem(isEnabled: { true }, setEnabled: { _ in })
            model.show(DemoJobs.all, at: now)
            model.disk.setOn(true)
            model.disk.show(.ready(DemoDisk.quiet.summary(at: now)), at: now)
            model.usage.setOn(true)
            model.usage.showsNumbers = true
            model.usage.show(DemoUsage(now: now, calendar: calendar).ready, at: now)
            model.keepAwake.start()
            return model
        }
        func shot(
            _ name: String, _ model: AppModel, sizes: [(String, CGSize)] = partSizes, showsEnd: Bool = true
        ) throws {
            for (suffix, size) in sizes {
                model.popoverSize = size
                for (tone, appearance) in [("", NSAppearance.Name.aqua), ("-dark", .darkAqua)] {
                    try render(
                        PopoverView(model: model, sceneMoment: SceneMoment(), showsSettingsEnd: showsEnd),
                        to: directory.appending(path: "keep-awake-\(name)\(suffix)\(tone).png"), size: size,
                        appearance: NSAppearance(named: appearance))
                }
            }
        }
        let initial = [("", PopoverSizing.initial)]
        let allOn = KeepAwakeRules(isManualOn: true, isAppsOn: true, apps: DemoApps.chosen, isScheduleOn: true)
        let model = makeModel(.twentyFourHour)
        model.screen = .settings
        try shot("off", model)
        model.keepAwake.rules = allOn
        try shot("on", model)
        // Tall enough to show the whole section, on a page whose end is in view.
        try shot("on-whole-page", model, sizes: [("", CGSize(width: 360, height: 1080))])

        model.openAppPicker()
        try shot("choose-app", model)
        model.appSearchText = "re"
        try shot("choose-app-search", model, sizes: initial)
        model.appSearchText = "billing"
        try shot("choose-app-no-matches", model, sizes: initial)
        // Back in Settings, Keep awake is where the user left it.
        model.popoverSize = PopoverSizing.initial
        try render(
            PopoverView(model: model, sceneMoment: SceneMoment()),
            to: directory.appending(path: "keep-awake-return.png")
        ) {
            model.settingsScrollOffset = 600
            model.back()
        }

        for (name, rules) in [
            ("resting", KeepAwakeRules()),
            ("app", KeepAwakeRules(isAppsOn: true, apps: DemoApps.chosen)),
            ("schedule", KeepAwakeRules(isScheduleOn: true)),
            ("manual", KeepAwakeRules(isManualOn: true)),
            ("several", KeepAwakeRules(isManualOn: true, isAppsOn: true, apps: DemoApps.chosen)),
        ] {
            model.keepAwake.rules = rules
            model.screen = .schedule
            try shot("footer-\(name)", model)
        }
        for screen in [AppModel.Screen.disk, .usage] {
            model.screen = screen
            try shot("footer-\(screen)", model, sizes: initial)
        }
        model.keepAwake.rules = KeepAwakeRules(isAppsOn: true, apps: [DemoApps.longNamed], isScheduleOn: true)
        model.screen = .schedule
        try shot("footer-long-name", model, sizes: initial)

        let twelveHour = makeModel(.twelveHour)
        twelveHour.keepAwake.rules = KeepAwakeRules(isManualOn: true, isScheduleOn: true)
        try shot("footer-12-hour", twelveHour, sizes: initial)
        twelveHour.keepAwake.rules = allOn
        twelveHour.screen = .settings
        try shot("on-12-hour", twelveHour, sizes: initial)
    }
}

/// Invented apps, as in the approved frames, with small drawings for icons.
@MainActor
enum DemoApps {
    private enum Drawing: String {
        case lines = "M5 5.5H13M5 8H13M5 10.5H13M5 13H9"
        case bars = "M5 13.5V10.5M9 13.5V5.5M13 13.5V8"
        case sound = "M4.5 8.5V10.5M7.5 6V13M10.5 7.5V11.5M13.5 8.5V10.5"
        case play = "M6.5 5L13 9L6.5 13Z"
        case box = "M4.5 7L6 4.5H12L13.5 7V13.5H4.5ZM4.5 7H13.5M7.5 9.5H10.5"
        case map = "M4 5.5L7.5 4.5L10.5 5.5L14 4.5V12.5L10.5 13.5L7.5 12.5L4 13.5ZM7.5 4.5V12.5M10.5 5.5V13.5"
        case picture = "M4 13.5L7.5 9L9.5 11.5L11 10L14 13.5ZM13 6a1 1 0 1 1-2 0a1 1 0 1 1 2 0"
    }

    private static let drawings: [(name: String, drawing: Drawing)] = [
        ("Quillnest", .lines), ("Sales Charts", .bars), ("Sound Recorder", .sound), ("Video Exporter", .play),
        ("Archive Box", .box), ("Budget Sheets", .bars), ("Map Maker", .map), ("Photo Backup", .picture),
        ("Podcast Editor", .sound), ("Recipe Notes", .lines), ("Slide Maker", .bars), ("Trail Finder", .map),
    ]

    private static func app(_ name: String) -> KeepAwakeApp {
        KeepAwakeApp(
            bundleIdentifier: "com.example.\(name.lowercased().replacing(" ", with: "-"))", name: name)
    }

    static let longNamed = app("Very Long Video Exporter Name")
    /// The four open apps of the approved frame.
    private static let open = drawings.prefix(4).map { app($0.name) }
    static let chosen = [app("Video Exporter"), app("Photo Backup")]
    /// As many as the approved frame counts: 64.
    private static let installed = drawings.map { app($0.name) } + (1...52).map { app("Workbench \($0)") }
    private static let icons = Dictionary(
        uniqueKeysWithValues: drawings.map { (app($0.name).bundleIdentifier, icon($0.drawing)) })

    /// The open apps, one that only the footer's long name needs, and a background process that is never listed.
    final class Events: SystemEvents {
        let runningApps = DemoApps.open + [DemoApps.longNamed, DemoApps.app("Background Helper")]
        func start(onChange: @escaping @MainActor () -> Void) {}
        func stop() {}
    }

    final class Directory: AppDirectory {
        private let installed = DemoApps.installed
        let dockBundleIDs = Set(DemoApps.open.map(\.bundleIdentifier))
        nonisolated func installedApps() -> [KeepAwakeApp] { installed }
        func icon(for bundleIdentifier: String) -> NSImage? { DemoApps.icons[bundleIdentifier] }
    }

    /// An outlined tile around a drawing, in the palette of whatever appearance it is drawn in.
    private static func icon(_ drawing: Drawing) -> NSImage {
        let outline = Path(svg: drawing.rawValue)
            .strokedPath(StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)).cgPath
        let (panel, muted, ink) = (NSColor(Theme.panel), NSColor(Theme.inkMuted), NSColor(Theme.ink))
        return NSImage(size: CGSize(width: AppIcon.side, height: AppIcon.side), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let tile = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 4.5, yRadius: 4.5)
            panel.setFill()
            tile.fill()
            muted.setStroke()
            tile.stroke()
            context.addPath(outline)
            context.setFillColor(ink.cgColor)
            context.fillPath()
            return true
        }
    }
}
