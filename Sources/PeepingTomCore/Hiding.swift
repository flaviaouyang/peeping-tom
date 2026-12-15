import Foundation

/// The schedule's sections, in the order it lists them.
public enum JobSection: String, CaseIterable, Sendable {
    case nextUp, later, interval, alwaysOn, atLoad, onEvents, off

    /// The section's heading.
    public var title: String {
        switch self {
        case .nextUp: "Next up"
        case .later: "Later"
        case .interval: "Every so often"
        case .alwaysOn: "Always on"
        case .atLoad: "At login or boot"
        case .onEvents: "On events"
        case .off: "Off"
        }
    }
}

extension JobGroups {
    /// The jobs of one section, in its order.
    ///
    /// - Parameter section: The section.
    /// - Returns: Its jobs.
    public func jobs(in section: JobSection) -> [Job] {
        switch section {
        case .nextUp: nextUp.map(\.job)
        case .later: later.map(\.job)
        case .interval: interval
        case .alwaysOn: alwaysOn
        case .atLoad: atLoad
        case .onEvents: onEvents
        case .off: disabled
        }
    }

    /// The same groups with only the jobs that pass a test, each in the section and order it had.
    ///
    /// - Parameter isIncluded: Whether to keep a job, given its section.
    /// - Returns: The filtered groups.
    public func filter(_ isIncluded: (Job, JobSection) -> Bool) -> JobGroups {
        var kept = self
        kept.nextUp.removeAll { !isIncluded($0.job, .nextUp) }
        kept.later.removeAll { !isIncluded($0.job, .later) }
        kept.interval.removeAll { !isIncluded($0, .interval) }
        kept.alwaysOn.removeAll { !isIncluded($0, .alwaysOn) }
        kept.atLoad.removeAll { !isIncluded($0, .atLoad) }
        kept.onEvents.removeAll { !isIncluded($0, .onEvents) }
        kept.disabled.removeAll { !isIncluded($0, .off) }
        return kept
    }
}

/// What the user has hidden from the schedule: single jobs and whole sections. Hiding changes only what the
/// app lists; the jobs themselves are never touched.
public struct HiddenItems: Equatable, Sendable {
    /// The ids of jobs hidden one by one.
    public var jobs: Set<String>
    /// Sections hidden whole. A section hides whichever jobs are in it at the time, so a job that moves to
    /// another section shows again.
    public var sections: Set<JobSection>

    private enum Key {
        static let jobs = "hiddenJobs"
        static let sections = "hiddenSections"
    }

    /// Creates a record of hidden items.
    ///
    /// - Parameters:
    ///   - jobs: The ids of jobs hidden one by one.
    ///   - sections: Sections hidden whole.
    public init(jobs: Set<String> = [], sections: Set<JobSection> = []) {
        self.jobs = jobs
        self.sections = sections
    }

    /// Reads the saved record, skipping anything it doesn't recognize.
    ///
    /// - Parameter defaults: Where it was saved.
    public init(defaults: UserDefaults) {
        self.init(
            jobs: Set(defaults.stringArray(forKey: Key.jobs) ?? []),
            sections: Set((defaults.stringArray(forKey: Key.sections) ?? []).compactMap(JobSection.init)))
    }

    /// Saves the record for later launches.
    ///
    /// - Parameter defaults: Where to save it.
    public func save(to defaults: UserDefaults) {
        defaults.set(jobs.sorted(), forKey: Key.jobs)
        defaults.set(sections.map(\.rawValue).sorted(), forKey: Key.sections)
    }
}

/// A section hidden whole, as the Hidden list shows it.
public struct HiddenSection: Equatable, Sendable, Identifiable {
    /// The section.
    public var section: JobSection
    /// How many jobs it holds now.
    public var jobCount: Int

    public var id: JobSection { section }
}

/// The schedule split into what shows and what the user has hidden.
public struct ScheduleSplit: Sendable {
    /// The jobs the schedule lists.
    public var shown: JobGroups
    /// The jobs hidden one by one, each in the section it would be listed in.
    public var hiddenJobs: JobGroups
    /// The sections hidden whole that the Hidden list shows, in the schedule's order.
    public var hiddenSections: [HiddenSection]
    /// How many jobs are hidden, one by one or with their section.
    public var hiddenCount: Int

    /// Splits grouped jobs.
    ///
    /// - Parameters:
    ///   - groups: The jobs left after the other filters, grouped.
    ///   - hidden: What the user has hidden.
    ///   - listsEmptySections: Whether a hidden section with no jobs is still listed, so it can be put back;
    ///     a search leaves these out.
    public init(groups: JobGroups, hidden: HiddenItems, listsEmptySections: Bool = true) {
        shown = groups.filter { !hidden.jobs.contains($0.id) && !hidden.sections.contains($1) }
        hiddenJobs = groups.filter { job, _ in hidden.jobs.contains(job.id) }
        hiddenSections = JobSection.allCases.filter(hidden.sections.contains)
            .map { HiddenSection(section: $0, jobCount: groups.jobs(in: $0).count) }
            .filter { listsEmptySections || $0.jobCount > 0 }
        hiddenCount = groups.count - shown.count
    }

    /// Whether the Hidden list has anything in it.
    public var hasHidden: Bool { hiddenCount > 0 || !hiddenSections.isEmpty }
}
