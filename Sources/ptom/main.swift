import Foundation
import PeepingTomCore

let usage = """
    Usage: ptom [--all] [--hours N]

    Lists what runs on this Mac in the next N hours (default 24), then the jobs
    that run on an interval, at load, or on events. Apple's jobs are hidden
    unless --all is given. Read-only.
    """

var includeApple = false
var hours = 24
let maxHours = 8_760
var arguments = CommandLine.arguments.dropFirst().makeIterator()
while let argument = arguments.next() {
    switch argument {
    case "--all":
        includeApple = true
    case "--hours":
        guard let value = arguments.next().flatMap(Int.init), (1...maxHours).contains(value) else {
            FileHandle.standardError.write(Data("--hours needs a whole number from 1 to \(maxHours)\n".utf8))
            exit(64)
        }
        hours = value
    case "-h", "--help":
        print(usage)
        exit(0)
    default:
        FileHandle.standardError.write(Data("Unknown option \(argument)\n\n\(usage)\n".utf8))
        exit(64)
    }
}

let calendar = Calendar.current
let now = Date()
let jobs = JobCatalog().load().filter { includeApple || !$0.source.isApple }
let window = DateInterval(start: now, duration: TimeInterval(hours * 3_600))
let clock = ClockStyle.current
let timeFormat = DateFormatter()
timeFormat.locale = Locale(identifier: "en_US_POSIX")
timeFormat.calendar = Calendar(identifier: .gregorian)
timeFormat.dateFormat = "EEE MMM d, \(clock.timeFormat)"

print("Next \(hours) hours")
for firing in Timeline.firings(of: jobs, in: window, calendar: calendar) {
    let origin = firing.job.origin.map { " (from \($0))" } ?? ""
    print("  \(timeFormat.string(from: firing.date))  \(firing.job.label)\(origin)")
}

func section(_ title: String, _ matches: (Job) -> Bool) {
    let found = jobs.filter { !$0.isOff && matches($0) }
    guard !found.isEmpty else { return }
    print("\n\(title)")
    for job in found {
        let state = job.status?.pid.map { " (running, pid \($0))" } ?? ""
        print("  \(job.label)\(state): \(job.describedTriggers.map { $0.summary(clock) }.joined(separator: "; "))")
    }
}

section("On an interval") { $0.intervalSeconds != nil }
section("Kept running") { $0.triggers.contains(.keepAlive) }
section("At load only") { $0.triggers == [.atLoad] }
section("On events") { !$0.isTimed && !$0.triggers.contains(.keepAlive) && $0.triggers != [.atLoad] }

let disabled = jobs.filter(\.isOff)
if !disabled.isEmpty {
    print("\nDisabled or not loaded: \(disabled.map(\.label).joined(separator: ", "))")
}
