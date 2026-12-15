import Foundation

/// A job with its next calendar firing.
public struct UpcomingJob: Hashable, Sendable, Identifiable {
    /// The job.
    public var job: Job
    /// Its next firing.
    public var date: Date

    public var id: String { job.id }
}

/// Jobs sorted into the groups the popover shows, each job in exactly one group.
public struct JobGroups: Sendable {
    /// Calendar jobs firing within the horizon, soonest first.
    public var nextUp: [UpcomingJob] = []
    /// Calendar jobs whose next firing is beyond the horizon, soonest first.
    public var later: [UpcomingJob] = []
    /// Jobs on a `StartInterval` and no calendar, shortest interval first.
    public var interval: [Job] = []
    /// Jobs kept running.
    public var alwaysOn: [Job] = []
    /// Jobs that only run when loaded, at login or boot.
    public var atLoad: [Job] = []
    /// Jobs started by paths, mounts or on demand.
    public var onEvents: [Job] = []
    /// Disabled jobs.
    public var disabled: [Job] = []

    /// Sorts jobs into groups.
    ///
    /// A job with a calendar trigger that fires goes by its next firing even if it also has
    /// other triggers; otherwise the first of interval, kept running and at load decides.
    ///
    /// - Parameters:
    ///   - jobs: Jobs to sort.
    ///   - now: The current moment.
    ///   - horizon: How far ahead counts as next up.
    ///   - calendar: Supplies the time zone.
    public init(jobs: [Job], now: Date, horizon: TimeInterval = 86_400, calendar: Calendar) {
        let end = now.addingTimeInterval(horizon)
        for job in jobs {
            if job.isOff {
                disabled.append(job)
            } else if job.intervalComesFirst(after: now, in: calendar) {
                interval.append(job)
            } else if let date = job.nextFire(after: now, in: calendar) {
                let upcoming = UpcomingJob(job: job, date: date)
                if date < end {
                    nextUp.append(upcoming)
                } else {
                    later.append(upcoming)
                }
            } else if job.triggers.contains(.keepAlive) {
                alwaysOn.append(job)
            } else if job.triggers.contains(.atLoad) {
                atLoad.append(job)
            } else {
                onEvents.append(job)
            }
        }
        nextUp.sort { ($0.date, $0.job.label) < ($1.date, $1.job.label) }
        later.sort { ($0.date, $0.job.label) < ($1.date, $1.job.label) }
        interval.sort { ($0.intervalSeconds ?? 0, $0.label) < ($1.intervalSeconds ?? 0, $1.label) }
    }

    /// Every job in the order the popover lists them: next up, later, then each other group.
    public var ordered: [Job] {
        (nextUp + later).map(\.job) + interval + alwaysOn + atLoad + onEvents + disabled
    }

    /// Number of jobs across all groups.
    public var count: Int {
        nextUp.count + later.count + interval.count + alwaysOn.count + atLoad.count + onEvents.count + disabled.count
    }
}

extension Job {
    /// Short human name. For launchd, the label's last meaningful dotted part, with dashes
    /// and underscores as spaces: "com.example.backup-nightly" gives "Backup nightly", and a
    /// generic last part keeps the one before it ("com.example.updater.agent" gives
    /// "Updater agent"; "com.example.sync.2" gives "Sync"). For cron, the program's file name.
    public var displayName: String {
        let base = source == .cron ? Self.programName(in: command.last ?? label) ?? label : launchdName
        let words = base.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    private static let genericParts: Set<String> = [
        "agent", "daemon", "helper", "service", "xpcservice", "launcher", "login", "main", "plist", "app",
    ]

    private var launchdName: String {
        let parts = label.split(separator: ".").map(String.init).filter { !$0.allSatisfy(\.isNumber) }
        guard let last = parts.last else { return label }
        guard Self.genericParts.contains(last.lowercased()), parts.count > 1 else { return last }
        return "\(parts[parts.count - 2]) \(last)"
    }

    /// The program a shell command line runs: the first word of its last `&&`, `||` or `;`
    /// step, after any `NAME=value` settings and an `env` prefix with its options, with
    /// quotes honoured.
    static func programName(in commandLine: String) -> String? {
        let words = lastStepWords(commandLine).drop { isAssignment($0) }
        let isEnv = words.first?.split(separator: "/").last == "env"
        let program = isEnv ? words.dropFirst().first { !isAssignment($0) && !$0.hasPrefix("-") } : words.first
        guard let name = program?.split(separator: "/").last, !name.isEmpty else { return nil }
        return String(name)
    }

    private static func isAssignment(_ word: String) -> Bool {
        guard let equals = word.firstIndex(of: "="), let first = word.first else { return false }
        return (first.isLetter || first == "_")
            && word[..<equals].allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    /// The words of the last non-empty step.
    private static func lastStepWords(_ text: String) -> [String] { shellSteps(text).last ?? [] }

    /// The words of each non-empty step of a shell command line, split on unquoted spaces, with quotes removed;
    /// an unquoted `;`, `&`, `&&`, `||` or line break ends a step (`>&`, `<&` and `&>` redirect instead).
    static func shellSteps(_ text: String) -> [[String]] {
        let characters = Array(text)
        var steps: [[String]] = []
        var current = ""
        var quote: Character?
        var inWord = false
        var stepEnded = true
        func endWord() {
            if inWord {
                if stepEnded { steps.append([]) }
                stepEnded = false
                steps[steps.count - 1].append(current)
            }
            current = ""
            inWord = false
        }
        for (index, character) in characters.enumerated() {
            let previous = index > 0 ? characters[index - 1] : nil
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            if let open = quote {
                if character == open { quote = nil } else { current.append(character) }
            } else if character == "\"" || character == "'" {
                quote = character
                inWord = true
            } else if character == ";" || character == "\n" || (character == "|" && previous == "|")
                || (character == "&" && previous != ">" && previous != "<" && next != ">")
            {
                endWord()
                stepEnded = true
            } else if character == "|" || character == " " || character == "\t" {
                endWord()
            } else {
                current.append(character)
                inWord = true
            }
        }
        endWord()
        return steps
    }

    /// The next calendar firings after `date`, across all calendar triggers.
    ///
    /// - Parameters:
    ///   - date: The moment to search from.
    ///   - count: How many firings to return at most.
    ///   - calendar: Supplies the time zone.
    /// - Returns: Up to `count` firings, earliest first.
    public func nextFires(after date: Date, count: Int, in calendar: Calendar) -> [Date] {
        var found: [Date] = []
        var cursor = date
        while found.count < count, let next = nextFire(after: cursor, in: calendar) {
            found.append(next)
            cursor = next
        }
        return found
    }

    /// Whether the job's last run exited with a non-zero status.
    public var lastRunFailed: Bool {
        guard let status = status?.lastExitStatus else { return false }
        return status != 0
    }
}
