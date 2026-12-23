import AppKit
import PeepingTomCore
import SwiftUI

extension Snapshot {
    /// Writes the Usage page in every state, light and dark, at the initial, smallest and an enlarged size, with the
    /// end of Settings, where its switches are; then the page on a 12-hour clock.
    static func writeUsage(calendar: Calendar, to directory: URL) throws {
        let suite = "io.github.flaviaouyang.peeping-tom.snapshot-usage"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        // The day of the approved frames.
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 8, minute: 52)) ?? Date()
        let demo = DemoUsage(now: now, calendar: calendar)
        // Without readers no tool is asked, even while Usage is on.
        func makeModel(_ clock: ClockStyle) -> AppModel {
            let model = AppModel(loader: { [] }, defaults: defaults, clock: clock)
            model.loginItem = LoginItem(isEnabled: { true }, setEnabled: { _ in })
            model.show(DemoJobs.all, at: now)
            model.screen = .usage
            return model
        }
        let model = makeModel(.twentyFourHour)
        func shot(_ name: String, sizes: [(String, CGSize)] = partSizes, showsResets: Bool = false) throws {
            for (suffix, size) in sizes {
                model.popoverSize = size
                for (tone, appearance) in [("", NSAppearance.Name.aqua), ("-dark", .darkAqua)] {
                    try render(
                        PopoverView(
                            model: model, sceneMoment: SceneMoment(), showsSettingsEnd: true, showsResets: showsResets),
                        to: directory.appending(path: "\(name)\(suffix)\(tone).png"), size: size,
                        appearance: NSAppearance(named: appearance))
                }
            }
        }
        let initial = [("", PopoverSizing.initial)]
        try shot("usage-off")
        model.screen = .settings
        try shot("settings-usage-off")
        model.screen = .usage
        model.disk.setOn(true)
        model.disk.show(.ready(DemoDisk.quiet.summary(at: now)), at: now)
        model.usage.setOn(true)
        try shot("usage-checking", sizes: initial)
        model.usage.show(demo.cannotRead, at: now)
        try shot("usage-cant-read")
        model.usage.show(demo.outOfDate, at: now)
        try shot("usage-out-of-date", sizes: initial)
        model.usage.show(demo.expiringReset, at: now)
        try shot("usage-reset-expiring", sizes: initial)
        try shot("usage-reset-expiring-open", sizes: initial, showsResets: true)
        model.usage.show(demo.ready, at: now)
        try shot("usage")
        try shot("usage-resets-open", showsResets: true)
        let twelveHour = makeModel(.twelveHour)
        twelveHour.usage.show(demo.cannotRead, at: now)
        try render(PopoverView(model: twelveHour), to: directory.appending(path: "usage-cant-read-12-hour.png"))
        twelveHour.usage.show(demo.ready, at: now)
        try render(
            PopoverView(model: twelveHour, showsResets: true),
            to: directory.appending(path: "usage-resets-open-12-hour.png"))
        try writeMenuBarUsage(demo: demo, to: directory)
        model.usage.showsNumbers = true
        model.screen = .settings
        try shot("settings-usage")
        for vendor in UsageVendor.allCases { model.usage.set(vendor, isOn: false) }
        model.screen = .usage
        try shot("usage-no-vendor", sizes: initial)
    }

    /// Writes the menu bar numbers on a light and a dark strip: as approved, then with vendors that can't be read
    /// and with several numbers nearly used up; then the cup of a Mac kept awake, with the numbers and without, and
    /// Tom alone beside it to compare.
    private static func writeMenuBarUsage(demo: DemoUsage, to directory: URL) throws {
        for (name, readings) in [
            ("menubar-usage", demo.menuBar), ("menubar-usage-unknown", demo.cannotRead),
            ("menubar-usage-alerts", demo.nearlyUsedUp),
        ] {
            var usage: [UsageVendor: VendorUsage] = [:]
            for reading in readings {
                if usage[reading.vendor]?.update(with: reading) == nil { usage[reading.vendor] = VendorUsage(reading) }
            }
            guard
                let numbers = UsageMenuBar(
                    isOn: true, showsNumbers: true, vendors: Set(UsageVendor.allCases), usage: usage, now: demo.now)
            else { continue }
            try writeStrips(MenuBarUsage.image(numbers), name: name, to: directory)
            if name == "menubar-usage" {
                try writeStrips(MenuBarUsage.image(numbers, isAwake: true), name: "menubar-usage-awake", to: directory)
            }
        }
        try writeStrips(MenuBarUsage.image(nil), name: "menubar-resting", to: directory)
        try writeStrips(MenuBarUsage.image(nil, isAwake: true), name: "menubar-awake", to: directory)
    }

    /// Writes an image on a light and a dark strip.
    private static func writeStrips(_ image: NSImage, name: String, to directory: URL) throws {
        for (tone, appearance, ground) in [
            ("light", NSAppearance.Name.aqua, 0xDFE3EE), ("dark", .darkAqua, 0x18171C),
        ] {
            try writeStrip(
                image, appearance: appearance, ground: ground, to: directory.appending(path: "\(name)-\(tone).png"))
        }
    }

    /// Writes an image at twice its size on a strip as high as a menu bar.
    private static func writeStrip(_ image: NSImage, appearance: NSAppearance.Name, ground: Int, to url: URL) throws {
        let size = CGSize(width: image.size.width + 24, height: 24)
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0)
        else { throw CocoaError(.fileWriteUnknown) }
        // Set before the context is made, so that it draws at twice the size.
        bitmap.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw CocoaError(.fileWriteUnknown) }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
            NSColor(
                srgbRed: CGFloat(ground >> 16 & 0xFF) / 255, green: CGFloat(ground >> 8 & 0xFF) / 255,
                blue: CGFloat(ground & 0xFF) / 255, alpha: 1
            ).setFill()
            CGRect(origin: .zero, size: size).fill()
            image.draw(in: CGRect(origin: CGPoint(x: 12, y: 1), size: image.size))
        }
        try bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// Invented readings of the three vendors; the first two sets match the approved frames.
struct DemoUsage {
    let now: Date
    let calendar: Calendar

    private static let hour: TimeInterval = 3_600
    private static let day: TimeInterval = 86_400

    private func limit(
        _ window: UsageLimit.Window, _ scope: String? = nil, used: Double, left: TimeInterval?
    ) -> UsageLimit {
        UsageLimit(
            window: window, scope: scope, usedPercent: used,
            windowDuration: window == .session ? 5 * Self.hour : 7 * Self.day, resetsAt: left.map { now + $0 })
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return calendar.date(from: parts) ?? now
    }

    /// Claude, with two limit resets of which the first expires at a given time.
    private func claude(firstExpires: Date) -> UsageReading {
        let weekLeft = 4 * Self.day + 15 * Self.hour
        return UsageReading(
            vendor: .claude, state: .ready, readAt: now, plan: "Pro",
            limits: [
                limit(.session, used: 27, left: 2 * Self.hour + 51 * 60), limit(.weekly, used: 56, left: weekLeft),
                limit(.weekly, "Fable", used: 45, left: weekLeft),
            ],
            resets: LimitResets(
                availableCount: 2,
                resets: [
                    .init(
                        title: "Full reset", status: nil, expiresAt: firstExpires,
                        clears: ["session", "weekly_all", "fable"], usableNow: true, resetsLeft: 1),
                    .init(
                        title: "Fable reset", status: nil, expiresAt: date(2027, 3, 9, 23, 59), clears: ["fable"],
                        usableNow: true, resetsLeft: 1),
                ], readAt: date(2026, 12, 21, 22, 18)))
    }

    /// Antigravity, in its tool's order: the week first. Its plan is never known.
    private var antigravity: UsageReading {
        UsageReading(
            vendor: .antigravity, state: .ready, readAt: now,
            limits: [
                limit(.weekly, "Gemini", used: 76, left: 3 * Self.day + 12 * Self.hour),
                limit(.session, "Gemini", used: 2, left: 3 * Self.hour + 34 * 60),
                limit(.weekly, "Other", used: 0, left: nil), limit(.session, "Other", used: 0, left: nil),
            ])
    }

    private func chatGPT(readAt: Date, session: TimeInterval, weekly: Double) -> UsageReading {
        UsageReading(
            vendor: .chatGPT, state: .ready, readAt: readAt, plan: "Plus",
            limits: [
                limit(.session, used: 0, left: session),
                limit(.weekly, used: weekly, left: 3 * Self.day + 20 * Self.hour),
            ],
            resets: LimitResets(availableCount: 0, resets: []),
            tokens: TokenHistory(days: ["2026-12-21": 8_400_000, "2026-12-10": 204_200_000]))
    }

    /// Every vendor read, with ChatGPT's week nearly used up.
    var ready: [UsageReading] {
        [
            claude(firstExpires: date(2026, 12, 25, 23, 59)), antigravity,
            chatGPT(readAt: now, session: 4 * Self.hour + 56 * 60, weekly: 94),
        ]
    }

    /// The numbers of the approved menu bar frame.
    var menuBar: [UsageReading] {
        [
            claude(firstExpires: date(2026, 12, 25, 23, 59)), antigravity,
            chatGPT(readAt: now, session: 4 * Self.hour + 56 * 60, weekly: 92),
        ]
    }

    /// Both of Claude's numbers and Antigravity's week nearly used up, and ChatGPT's session used up.
    var nearlyUsedUp: [UsageReading] {
        func reading(_ vendor: UsageVendor, _ session: Double, _ weekly: Double) -> UsageReading {
            UsageReading(
                vendor: vendor, state: .ready, readAt: now,
                limits: [
                    limit(.session, used: session, left: Self.hour), limit(.weekly, used: weekly, left: Self.day),
                ])
        }
        return [reading(.claude, 95, 92), reading(.antigravity, 2, 97), reading(.chatGPT, 100, 41)]
    }

    /// Claude Code signed out, Antigravity missing, and Codex silent since last night.
    var cannotRead: [UsageReading] {
        [
            UsageReading(vendor: .claude, state: .signedOut, readAt: now),
            UsageReading(vendor: .antigravity, state: .notInstalled, readAt: now),
            chatGPT(readAt: date(2026, 12, 21, 21, 40), session: -Self.hour, weekly: 41),
            UsageReading(vendor: .chatGPT, state: .notAnswering, readAt: now),
        ]
    }

    /// One tool too old and one silent, neither read before, beside Antigravity.
    var outOfDate: [UsageReading] {
        [
            UsageReading(vendor: .claude, state: .outOfDate, readAt: now), antigravity,
            UsageReading(vendor: .chatGPT, state: .notAnswering, readAt: now),
        ]
    }

    /// Nothing nearly used up, but a limit reset that expires tomorrow.
    var expiringReset: [UsageReading] {
        [
            claude(firstExpires: date(2026, 12, 23, 23, 59)), antigravity,
            chatGPT(readAt: now, session: 4 * Self.hour + 56 * 60, weekly: 41),
        ]
    }
}
