import Foundation

/// The words and amounts on the Disk page.
public enum DiskText {
    private static let gigabyte = 1e9

    /// An amount in decimal units, as disks are sold: "3.2 GB", "1.4 TB", "85 MB", "under 1 MB" or "0 GB".
    ///
    /// - Parameter bytes: The amount.
    /// - Returns: The label.
    public static func size(_ bytes: UInt64) -> String {
        let bytes = Double(bytes)
        let locale = Locale(identifier: "en_US_POSIX")
        switch bytes {
        case 0: return "0 GB"
        case ..<1e6: return "under 1 MB"
        case ..<(0.095 * gigabyte): return String(format: "%.0f MB", locale: locale, bytes / 1e6)
        case ..<(999.95 * gigabyte): return String(format: "%.1f GB", locale: locale, bytes / gigabyte)
        default: return String(format: "%.1f TB", locale: locale, bytes / 1e12)
        }
    }

    /// A limit in whole gigabytes: "50 GB".
    ///
    /// - Parameters:
    ///   - limit: The limit.
    ///   - limits: How much each allows.
    /// - Returns: The label.
    public static func limit(_ limit: DiskLimit, of limits: DiskLimits) -> String { "\(limits[limit]) GB" }

    /// What a limit covers, as Settings names it.
    ///
    /// - Parameter limit: The limit.
    /// - Returns: The label.
    public static func scope(_ limit: DiskLimit) -> String {
        switch limit {
        case .programHour: "One program, 1 hour"
        case .diskHour: "Whole disk, 1 hour"
        case .diskDay: "Whole disk, 24 hours"
        }
    }

    /// The line under a meter: "alert at 50 GB", or "over 50 GB alert" once the limit is reached.
    ///
    /// - Parameters:
    ///   - limit: The meter's limit.
    ///   - limits: How much each limit allows.
    ///   - isOver: Whether it is exceeded.
    /// - Returns: The line.
    public static func meterDetail(_ limit: DiskLimit, of limits: DiskLimits, isOver: Bool) -> String {
        let amount = self.limit(limit, of: limits)
        return isOver ? "over \(amount) alert" : "alert at \(amount)"
    }

    /// A fraction as a whole percentage: "22%", or "<1%" for less than half of one.
    ///
    /// - Parameter fraction: The fraction, from 0 to 1.
    /// - Returns: The label.
    public static func percent(_ fraction: Double) -> String {
        let percent = Int((fraction * 100).rounded())
        return percent == 0 && fraction > 0 ? "<1%" : "\(percent)%"
    }

    /// The line under a writer's name: "0.9 GB in the last hour" or "none in the last hour".
    ///
    /// - Parameter writer: The writer.
    /// - Returns: The line.
    public static func lastHour(_ writer: DiskWriter) -> String {
        "\(writer.hourBytes == 0 ? "none" : size(writer.hourBytes)) in the last hour"
    }

    /// The line under the writes that no program accounts for.
    ///
    /// - Parameter summary: The day.
    /// - Returns: The line, which also names the gaps in the readings when there were writes in them.
    public static func unnamedDetail(_ summary: DiskSummary) -> String {
        summary.gapBytes > 0 ? "system, short-lived or between checks" : "system and short-lived programs"
    }

    /// The title while a limit is exceeded: the program, or "Heavy writes" when only the whole disk is over one.
    ///
    /// - Parameter spike: The spike.
    /// - Returns: The title.
    public static func title(_ spike: DiskSpike) -> String { spike.program ?? "Heavy writes" }

    /// The line under the spike's title: "wrote 61.3 GB since about 07:55", or the whole disk's amount over the
    /// window whose limit is exceeded.
    ///
    /// - Parameters:
    ///   - spike: The spike.
    ///   - summary: The day it belongs to.
    ///   - calendar: Supplies the time zone.
    ///   - style: How times read.
    /// - Returns: The line.
    public static func detail(
        _ spike: DiskSpike, in summary: DiskSummary, calendar: Calendar, style: ClockStyle
    ) -> String {
        guard spike.program != nil else {
            return summary.exceeded.contains(.diskHour)
                ? "\(size(summary.hourBytes)) in the last hour" : "\(size(summary.dayBytes)) in the last 24 hours"
        }
        guard let since = spike.since else { return "wrote \(size(spike.bytes)) in the last hour" }
        return "wrote \(size(spike.bytes)) since about \(time(since, calendar: calendar, style: style))"
    }

    /// The Likely cause card: what happened, and a note on where that was found.
    ///
    /// A cause that can't account for all the bytes says how much it can.
    ///
    /// - Parameter spike: The spike.
    /// - Returns: The note at the right of the card's heading, and the reason under it.
    public static func cause(_ spike: DiskSpike) -> (note: String, reason: String) {
        guard spike.program != nil else { return ("unknown", "No single program stands out") }
        guard let cause = spike.cause else { return ("unknown", "No log or known job explains it") }
        if cause.size < spike.bytes { return ("explains up to \(size(cause.size))", cause.reason) }
        return (cause.source == .log ? "from its own log" : "from its own records", cause.reason)
    }

    /// The time of day alone, whatever the day.
    ///
    /// - Parameters:
    ///   - date: The moment.
    ///   - calendar: Supplies the time zone.
    ///   - style: How times read.
    /// - Returns: The label: "07:55" or "7:55AM".
    public static func time(_ date: Date, calendar: Calendar, style: ClockStyle) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return style.time(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }
}
