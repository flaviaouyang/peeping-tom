/// Words why the Mac is being kept awake.
public enum KeepAwakeText {
    /// The footer's reason: the first hold, with the number of others, such as "awake: Video Exporter +1".
    ///
    /// - Parameters:
    ///   - holds: The holds, the one to name first.
    ///   - style: How times read; 24-hour unless given.
    /// - Returns: The reason, or `nil` when nothing holds.
    public static func footer(_ holds: [KeepAwakeHold], style: ClockStyle = .twentyFourHour) -> String? {
        guard let first = holds.first else { return nil }
        let reason =
            switch first {
            case .app(let name): name
            case .schedule(let end): "schedule to \(style.time(hour: end.hour, minute: end.minute))"
            case .manual: "until turned off"
            }
        let others = holds.count - 1
        return others == 0 ? "awake: \(reason)" : "awake: \(reason) +\(others)"
    }
}
