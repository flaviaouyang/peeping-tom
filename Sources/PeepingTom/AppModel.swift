import Foundation
import Observation
import PeepingTomCore

/// What the popover shows: the jobs, how they group, and the user's filters.
@MainActor
@Observable
final class AppModel {
    /// Every job found, Apple's included.
    private(set) var jobs: [Job] = []
    /// The moment the groups and relative times are computed for.
    private(set) var now = Date()
    /// Whether a load is in progress.
    private(set) var isLoading = false
    /// Whether to include jobs Apple ships with macOS.
    var showsAppleJobs = false
    /// Text that filters jobs by name, label or command.
    var searchText = ""
    /// The job whose details are open, if any.
    var selectedJob: Job?
    /// Who reads in the scene; saved across launches.
    var character: SceneCharacter {
        didSet { defaults.set(character.rawValue, forKey: "character") }
    }
    /// What they hold; saved across launches.
    var activity: SceneActivity {
        didSet { defaults.set(activity.rawValue, forKey: "activity") }
    }

    let calendar = Calendar.current
    private let loader: @Sendable () -> [Job]
    private let defaults: UserDefaults
    private var ticker: Task<Void, Never>?

    /// Creates a model.
    ///
    /// - Parameters:
    ///   - loader: Reads the jobs; runs off the main thread.
    ///   - defaults: Where choices are saved; snapshots pass a throwaway suite.
    init(loader: @escaping @Sendable () -> [Job] = { JobCatalog().load() }, defaults: UserDefaults = .standard) {
        self.loader = loader
        self.defaults = defaults
        character = defaults.string(forKey: "character").flatMap(SceneCharacter.init) ?? .tom
        activity = defaults.string(forKey: "activity").flatMap(SceneActivity.init) ?? .newspaper
    }

    /// Jobs left after the Apple and search filters.
    var visibleJobs: [Job] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return jobs.filter { job in
            (showsAppleJobs || !job.source.isApple)
                && (query.isEmpty
                    || [job.displayName, job.label, job.command.joined(separator: " ")]
                        .contains { $0.localizedCaseInsensitiveContains(query) })
        }
    }

    /// Visible jobs, grouped.
    var groups: JobGroups { JobGroups(jobs: visibleJobs, now: now, calendar: calendar) }

    /// Number of Apple's jobs, for the filter's label.
    var appleJobCount: Int { jobs.count { $0.source.isApple } }

    /// Reloads jobs and keeps relative times fresh while the popover is open.
    func popoverDidOpen() {
        now = Date()
        reload()
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                guard (try? await Task.sleep(for: .seconds(60))) != nil else { return }
                self?.reload()
            }
        }
    }

    /// Stops refreshing.
    func popoverDidClose() {
        ticker?.cancel()
        ticker = nil
    }

    /// Reads every job again off the main thread.
    func reload() {
        guard !isLoading else { return }
        isLoading = true
        let loader = loader
        Task {
            let loaded = await Task.detached(priority: .userInitiated) { loader() }.value
            show(loaded, at: Date())
            isLoading = false
        }
    }

    /// Replaces the jobs and the moment they are shown for.
    ///
    /// - Parameters:
    ///   - loaded: The jobs.
    ///   - moment: The current moment.
    func show(_ loaded: [Job], at moment: Date) {
        jobs = loaded
        now = moment
        if let selected = selectedJob {
            selectedJob = loaded.first { $0.id == selected.id }
        }
    }
}
