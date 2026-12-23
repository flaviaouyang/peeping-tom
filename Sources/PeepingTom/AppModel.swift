import AppKit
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
    /// Whether a load the user asked for is in progress.
    private(set) var isRefreshing = false
    /// Whether a load has finished, so an empty list means no jobs rather than none read yet.
    private(set) var hasLoaded = false
    /// Set for a moment after a refresh the user asked for, so the footer can say it happened.
    private(set) var justRefreshed = false
    /// Whether to include jobs Apple ships with macOS; saved across launches.
    var showsAppleJobs: Bool {
        didSet {
            defaults.set(showsAppleJobs, forKey: "showsAppleJobs")
            regroup()
            changeRowFocus { $0.clear() }
        }
    }
    /// Text that filters jobs by name, label or command.
    var searchText = "" {
        didSet {
            regroup()
            changeRowFocus { $0.clear() }
        }
    }
    /// The jobs the schedule lists, grouped; rebuilt only when the jobs, the moment, the filters or what is hidden
    /// change, since grouping searches each job's next run.
    private(set) var groups = JobGroups(jobs: [], now: Date(), calendar: .current)
    /// The whole split behind ``groups``, read for what the user has hidden among the jobs left after the
    /// filters: the jobs hidden one by one, the sections hidden whole, and how many jobs that makes.
    private(set) var hiddenList = ScheduleSplit(
        groups: JobGroups(jobs: [], now: Date(), calendar: .current), hidden: HiddenItems())
    /// What the user has hidden from the schedule; saved across launches. Only the list changes: the app never
    /// touches a job.
    private(set) var hidden: HiddenItems {
        didSet {
            hidden.save(to: defaults)
            regroup()
            // With nothing left in it the Hidden list closes, so the next thing hidden starts behind its line.
            if !hiddenList.hasHidden { showsHidden = false }
            changeRowFocus { $0.keep(Set(rowOrder)) }
        }
    }
    /// Whether the Hidden list at the end of the schedule is open; closed again each time the popover opens.
    var showsHidden = false {
        didSet { changeRowFocus { $0.keep(Set(rowOrder)) } }
    }
    /// The job or section just hidden, which the footer names with a way to undo; snapshots set it directly.
    var lastHidden: HiddenChange?
    /// The section heading under the pointer, which shows its hide button once the pointer rests; snapshots set it
    /// directly.
    var pointedSection: JobSection?
    /// How times read; follows the Mac's 12- or 24-hour setting, read again each time the popover opens.
    private(set) var clock: ClockStyle
    /// The job whose details are open, if any.
    var selectedJob: Job? {
        didSet { changeRowFocus { $0.clearPointer() } }
    }
    /// Who reads in the scene; saved across launches.
    var character: SceneCharacter {
        didSet { defaults.set(character.rawValue, forKey: "character") }
    }
    /// What they hold; saved across launches.
    var activity: SceneActivity {
        didSet { defaults.set(activity.rawValue, forKey: "activity") }
    }
    /// Light, dark or with macOS, and the palette for each; saved across launches and applied at once.
    var appearance: AppearancePreferences {
        didSet {
            appearance.save(to: defaults)
            Theme.palettes.choice = appearance.palettes
            if appearance.mode != oldValue.mode { applyAppearanceMode(appearance.mode) }
        }
    }

    /// The popover's size as shown; saved across launches by ``savePopoverSize()``.
    var popoverSize: CGSize
    /// Where the popover opens, which bounds its size and places the grip.
    var sizing = PopoverSizing()

    /// Fits the saved size to the screen the popover is about to open on, without overwriting the saved size.
    ///
    /// - Parameters:
    ///   - anchor: Horizontal centre of the status item, in screen coordinates.
    ///   - screen: Visible frame of that screen.
    func preparePopover(anchor: CGFloat, screen: CGRect) {
        sizing = PopoverSizing(anchor: anchor, screen: screen)
        popoverSize = sizing.fit(PopoverSizing.saved(in: defaults))
    }

    /// Remembers the current size for later launches.
    func savePopoverSize() {
        defaults.set([popoverSize.width, popoverSize.height], forKey: "popoverSize")
    }

    /// The page the popover shows when no job is open.
    var screen = Screen.schedule {
        didSet {
            if let tab = PartTab(screen) { self.tab = tab }
            if screen == .settings, oldValue != .chooseApp { settingsScrollOffset = 0 }
            changeRowFocus { $0.clearPointer() }
        }
    }
    /// The part last shown, which Settings goes back to.
    private(set) var tab = PartTab.jobs
    /// The Disk part: its switch, its sampling and what it last read.
    let disk: DiskMonitor
    /// The Usage part: its switches, its checks and what they last found.
    let usage: UsageMonitor
    /// The Keep awake part: its rules and why the Mac is awake.
    let keepAwake: KeepAwakeMonitor
    /// The apps Keep awake can be told to watch, and their icons.
    let appLibrary: AppLibrary
    /// Text that filters the apps on the Choose an app page.
    var appSearchText = ""
    /// How far Settings is scrolled, kept while an app is chosen.
    @ObservationIgnored var settingsScrollOffset: CGFloat = 0
    /// The time field being typed in, if any, which gets the Return key.
    @ObservationIgnored var editedField: String?
    /// The Appearance control that last had keyboard focus, so focus survives the redraw a new palette causes.
    var appearanceFocus: AppearanceControl?
    /// How far the Appearance page is scrolled, kept for the same reason.
    var appearanceScrollOffset: CGFloat = 0
    /// The schedule row picked with the arrow keys, if any.
    private(set) var keyboardRow: String?
    /// The schedule row under the pointer, if any.
    private(set) var pointerRow: String?
    /// Counts arrow-key presses, so the list brings the picked row into view on each, even one that stays put.
    private(set) var keyboardMoves = 0
    /// Both rows and where the pointer is parked. Not observed: the parked spot changes with every scrolled frame,
    /// so only ``keyboardRow`` and ``pointerRow`` are published, and only when they change.
    @ObservationIgnored private var focus = RowFocus()
    /// The row focus whole; snapshots set it directly, since the pointer never moves there.
    var rowFocus: RowFocus {
        get { focus }
        set { changeRowFocus { $0 = newValue } }
    }
    /// Whether the search field should take focus when it next appears or now; it clears this once focused.
    var wantsSearchFocus = false
    /// Whether the popover is open; the scene animates only then.
    private(set) var isOpen = false
    /// Keyboard shortcuts; saved across launches.
    private(set) var shortcuts: ShortcutMap {
        didSet { defaults.set(try? JSONEncoder().encode(shortcuts), forKey: "shortcuts") }
    }
    /// What the shortcuts page says, and so which action's shortcut is being recorded.
    private(set) var shortcutHint = ShortcutHint.intro {
        didSet { announce(shortcutHint) }
    }
    /// The action whose shortcut is being recorded, if any. Setting it starts recording, or with `nil` stops and
    /// puts the hint back to its introduction.
    var recordingAction: ShortcutAction? {
        get { shortcutHint.recordingAction }
        set { shortcutHint = newValue.map(ShortcutHint.recording) ?? .intro }
    }
    /// The app's login item; the app delegate sets it when ``LoginItem/isAvailable(identifier:path:)`` allows, so
    /// tests and snapshots never touch the system's.
    var loginItem: LoginItem? {
        didSet { readLoginItem() }
    }
    /// Whether the app opens at login, as last read from the system, or nil without a ``loginItem``.
    private(set) var opensAtLogin: Bool?
    /// Closes the popover; set by the app delegate.
    var closePopover: () -> Void = {}
    /// Looks for a new version and installs it, or nil where the app can't replace itself: unbundled, or run from
    /// the disk image.
    var updateInApp: (() -> Void)?
    /// Opens the popover unless it is open; set by the app delegate.
    var showPopover: () -> Void = {}
    /// Gives the popover the light or dark appearance, or the system's; set by the app delegate.
    var applyAppearanceMode: (AppearanceMode) -> Void = { _ in }

    /// The popover's pages besides a job's details.
    enum Screen { case schedule, disk, usage, settings, shortcuts, appearance, chooseApp }

    /// The Gregorian calendar in the Mac's time zone, following a change of zone while the app runs.
    let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }()
    private let loader: @Sendable () -> [Job]
    private let defaults: UserDefaults
    private var ticker: Task<Void, Never>?

    /// Creates a model.
    ///
    /// - Parameters:
    ///   - loader: Reads the jobs; runs off the main thread.
    ///   - defaults: Where choices are saved; snapshots pass a throwaway suite.
    ///   - now: The moment to show until the first load; snapshots pin it.
    ///   - clock: How times read; snapshots pin it, so their pictures don't follow this Mac's setting.
    ///   - diskRecorder: Makes what samples the disk while Disk is on; only the app itself passes one, so tests and
    ///     snapshots never read this Mac's disk.
    ///   - usageReaders: What asks each vendor's tool while Usage is on; only the app itself passes them, so tests
    ///     and snapshots never run a tool.
    ///   - powerAssertion: What keeps the Mac awake; only the app itself passes one, so tests and snapshots never
    ///     do.
    ///   - displayAssertion: What keeps the display on too, passed likewise.
    ///   - systemEvents: Reports open apps and clock changes; only the app itself passes this Mac's.
    ///   - appDirectory: Finds the installed apps and their icons; only the app itself passes this Mac's, so tests
    ///     and snapshots never read them.
    ///   - keepAwakeNow: The moment Keep awake's schedule is judged at; snapshots pin it.
    init(
        loader: @escaping @Sendable () -> [Job] = { JobCatalog().load() }, defaults: UserDefaults = .standard,
        now: Date = Date(), clock: ClockStyle = .current, diskRecorder: (@Sendable () -> DiskRecorder)? = nil,
        usageReaders: [UsageVendor: any UsageReader] = [:],
        powerAssertion: (any PowerAssertion)? = nil, displayAssertion: (any PowerAssertion)? = nil,
        systemEvents: (any SystemEvents)? = nil, appDirectory: (any AppDirectory)? = nil,
        keepAwakeNow: @escaping () -> Date = Date.init
    ) {
        self.loader = loader
        self.defaults = defaults
        self.now = now
        self.clock = clock
        disk = DiskMonitor(defaults: defaults, makeRecorder: diskRecorder)
        usage = UsageMonitor(defaults: defaults, readers: usageReaders)
        keepAwake = KeepAwakeMonitor(
            defaults: defaults, assertion: powerAssertion, displayAssertion: displayAssertion, events: systemEvents,
            calendar: calendar, now: keepAwakeNow)
        appLibrary = AppLibrary(directory: appDirectory)
        showsAppleJobs = defaults.bool(forKey: "showsAppleJobs")
        let typable = KeyCombo.unmodifiedCharacters()
        shortcuts =
            defaults.data(forKey: "shortcuts").flatMap { try? JSONDecoder().decode(ShortcutMap.self, from: $0) }?
            .keepingRecordable { typable.isEmpty || typable.contains($0) } ?? .defaults
        character = defaults.string(forKey: "character").flatMap(SceneCharacter.init) ?? .tom
        activity = defaults.string(forKey: "activity").flatMap(SceneActivity.init) ?? .newspaper
        popoverSize = PopoverSizing.saved(in: defaults)
        appearance = AppearancePreferences(defaults: defaults)
        hidden = HiddenItems(defaults: defaults)
        Theme.palettes.choice = appearance.palettes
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

    private func regroup() {
        let isSearching = !searchText.trimmingCharacters(in: .whitespaces).isEmpty
        let split = ScheduleSplit(
            groups: JobGroups(jobs: visibleJobs, now: now, calendar: calendar), hidden: hidden,
            listsEmptySections: !isSearching)
        groups = split.shown
        hiddenList = split
    }

    /// The ids of the rows the arrow keys move through: the listed jobs, then the hidden ones while they show.
    var rowOrder: [String] {
        (groups.ordered + (showsHidden ? hiddenList.hiddenJobs.ordered : [])).map(\.id)
    }

    /// The job a schedule row stands for, listed or hidden.
    ///
    /// - Parameter id: The row's id.
    /// - Returns: The job, if a row has that id.
    func rowJob(_ id: String) -> Job? {
        (groups.ordered + hiddenList.hiddenJobs.ordered).first { $0.id == id }
    }

    /// Something just hidden.
    enum HiddenChange: Equatable {
        case job(id: String, name: String)
        case section(JobSection)

        /// What the footer says: "Sync notes hidden".
        var text: String {
            switch self {
            case .job(_, let name): "\(name) hidden"
            case .section(let section): "\(section.title) hidden"
            }
        }
    }

    /// Whether a job is hidden on its own.
    ///
    /// - Parameter job: The job.
    /// - Returns: Whether the user hid it; a job hidden only with its section doesn't count.
    func isHidden(_ job: Job) -> Bool { hidden.jobs.contains(job.id) }

    /// Takes a job off the schedule and closes its details. The job itself is untouched.
    ///
    /// - Parameter job: The job.
    func hide(_ job: Job) {
        hidden.jobs.insert(job.id)
        lastHidden = .job(id: job.id, name: job.displayName)
        if selectedJob?.id == job.id { selectedJob = nil }
        announceHiding()
    }

    /// Takes a section off the schedule, with whichever jobs are in it.
    ///
    /// - Parameter section: The section.
    func hide(_ section: JobSection) {
        hidden.sections.insert(section)
        lastHidden = .section(section)
        pointedSection = nil
        announceHiding()
    }

    /// Tells VoiceOver what was just hidden and that it can be undone, since the row vanishes without a word.
    private func announceHiding() {
        guard let text = lastHidden?.text, let app = NSApp else { return }
        NSAccessibility.post(
            element: app, notification: .announcementRequested,
            userInfo: [
                .announcement: "\(text). Undo is in the footer.",
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ])
    }

    /// Lists a hidden job again.
    ///
    /// - Parameter job: The job.
    func putBack(_ job: Job) {
        hidden.jobs.remove(job.id)
        lastHidden = nil
    }

    /// Lists a hidden section again; jobs in it that were hidden one by one stay hidden.
    ///
    /// - Parameter section: The section.
    func putBack(_ section: JobSection) {
        hidden.sections.remove(section)
        lastHidden = nil
    }

    /// Takes back the last hiding.
    func undoHide() {
        switch lastHidden {
        case .job(let id, _): hidden.jobs.remove(id)
        case .section(let section): hidden.sections.remove(section)
        case nil: break
        }
        lastHidden = nil
    }

    /// What the schedule shows under the search field.
    var scheduleContent: ScheduleContent {
        ScheduleContent(
            hasLoaded: hasLoaded, isRefreshing: isRefreshing, visibleCount: groups.count,
            hiddenCount: showsAppleJobs ? 0 : appleJobCount, userHiddenCount: hiddenList.hiddenCount,
            showsHidden: showsHidden, searchText: searchText)
    }

    /// The jobs' log files that can be opened, checked off the main thread with each load; snapshots set it.
    var readableLogs: Set<String> = []

    /// The logs among the jobs that are readable regular files, after following links, plus any in a folder
    /// macOS guards with a privacy prompt, which is offered without probing it.
    nonisolated private static func readableLogs(in jobs: [Job]) -> Set<String> {
        Set(
            jobs.flatMap(\.logPaths).filter { path in
                switch GuardedFolders.follow(path) {
                case .guarded: return true
                case .endless: return false
                case .path(let path):
                    let type =
                        try? FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType
                    return type == .typeRegular && FileManager.default.isReadableFile(atPath: path)
                }
            })
    }

    /// Number of Apple's jobs, for the filter's label.
    var appleJobCount: Int { jobs.count { $0.source.isApple } }

    /// Runs a keyboard action.
    ///
    /// - Parameter action: The action.
    func perform(_ action: ShortcutAction) {
        switch action {
        case .search:
            selectedJob = nil
            // Choose an app has a search field of its own.
            if screen != .chooseApp { screen = .schedule }
            wantsSearchFocus = true
        case .refresh:
            reload(acknowledged: true)
            if screen == .disk { disk.refresh() }
            if screen == .usage { usage.refresh() }
        case .previous: moveHighlight(by: -1)
        case .next: moveHighlight(by: 1)
        case .open:
            guard selectedJob == nil, screen == .schedule, let id = keyboardRow else { return }
            selectedJob = rowJob(id)
        case .settings:
            selectedJob = nil
            screen = .settings
        case .back: back()
        case .quit: NSApp.terminate(nil)
        }
    }

    /// Opens the popover on a part's page, closing whatever else it showed; a click on a notification does this.
    ///
    /// - Parameter part: The part.
    func open(_ part: PartTab) {
        recordingAction = nil
        selectedJob = nil
        screen = part.screen
        showPopover()
    }

    /// Goes back one page: from a job to the schedule, from Settings to the part it was opened from, from shortcuts,
    /// Appearance or Choose an app to Settings; on the schedule it clears the row picked with the arrow keys, then
    /// closes the popover.
    func back() {
        if recordingAction != nil {
            recordingAction = nil
        } else if selectedJob != nil {
            selectedJob = nil
        } else if screen == .shortcuts || screen == .appearance || screen == .chooseApp {
            screen = .settings
        } else if screen == .settings {
            screen = tab.screen
        } else if screen == .schedule, keyboardRow != nil {
            // As in the approved study, Esc first clears the keyboard's marker.
            changeRowFocus { $0.clearKeyboard() }
        } else {
            closePopover()
        }
    }

    /// Handles a key press: records it when a shortcut is being recorded, otherwise runs its action. A held key's
    /// repeats are swallowed unless its action moves through the schedule.
    ///
    /// - Parameters:
    ///   - combo: The pressed combination.
    ///   - isRepeat: Whether the press is the key repeating while held.
    /// - Returns: Whether the press was used.
    func handle(_ combo: KeyCombo, isRepeat: Bool = false) -> Bool {
        if isRepeat, recordingAction != nil { return true }
        if let action = recordingAction {
            // Esc alone always cancels, so the keyboard can leave recording.
            if combo == KeyCombo(.escape) {
                recordingAction = nil
                return true
            }
            var updated = shortcuts
            do {
                try updated.assign(combo, to: action)
                shortcuts = updated
                shortcutHint = .saved(combo, for: action)
            } catch {
                shortcutHint = .refused(combo, error, recording: action)
            }
            return true
        }
        // Return finishes a time being typed.
        if editedField != nil, combo == KeyCombo(.returnKey) { return false }
        guard let action = shortcuts.action(for: combo) else { return false }
        if !isRepeat || action.repeatsWhileHeld { perform(action) }
        return true
    }

    /// Reads a new hint to VoiceOver, even one that repeats the last, and refusals before anything else queued.
    /// The introduction isn't read: it only comes back when recording ends.
    private func announce(_ hint: ShortcutHint) {
        guard hint != .intro, let app = NSApp else { return }
        let priority: NSAccessibilityPriorityLevel = hint.isProblem ? .high : .medium
        NSAccessibility.post(
            element: app, notification: .announcementRequested,
            userInfo: [.announcement: hint.spoken, .priority: priority.rawValue])
    }

    /// Puts every shortcut back to its default.
    func restoreDefaultShortcuts() {
        shortcuts = .defaults
        shortcutHint = .restored
    }

    private func moveHighlight(by step: Int) {
        guard selectedJob == nil, screen == .schedule else { return }
        changeRowFocus { $0.move(by: step, in: rowOrder, pointerAt: NSEvent.mouseLocation) }
        keyboardMoves += 1
    }

    /// Tells the schedule where the pointer is over its rows.
    ///
    /// - Parameters:
    ///   - id: The row the report is about.
    ///   - isInside: Whether the pointer is over it; `false` when it has just left.
    func pointer(over id: String, isInside: Bool) {
        // A row's exit can arrive after the next row's entry; it then says nothing new.
        guard isInside || pointerRow == id else { return }
        changeRowFocus { $0.hover(isInside ? id : nil, pointerAt: NSEvent.mouseLocation) }
    }

    /// Tells the schedule its list scrolled, which dismisses the pointer's row until the pointer moves.
    func listDidScroll() {
        pointedSection = nil
        changeRowFocus { $0.scrolled(pointerAt: NSEvent.mouseLocation) }
    }

    /// Changes the row focus, publishing each row only when it really changes, since every pointer movement
    /// reports.
    private func changeRowFocus(_ change: (inout RowFocus) -> Void) {
        change(&focus)
        if keyboardRow != focus.keyboard { keyboardRow = focus.keyboard }
        if pointerRow != focus.pointer { pointerRow = focus.pointer }
    }

    /// Turns opening at login on or off, then reads the result back, so a refused change leaves the switch as it was.
    ///
    /// - Parameter enabled: Whether the app should open at login.
    func setOpensAtLogin(_ enabled: Bool) {
        do {
            try loginItem?.setEnabled(enabled)
        } catch {
            NSLog("Peeping Tom couldn't %@ its login item: %@", enabled ? "add" : "remove", "\(error)")
        }
        readLoginItem()
    }

    /// Reads the login item again, since it can also change in System Settings.
    private func readLoginItem() {
        opensAtLogin = loginItem?.isEnabled()
    }

    /// Reloads jobs and keeps relative times fresh while the popover is open.
    func popoverDidOpen() {
        isOpen = true
        clock = .current
        readLoginItem()
        now = Date()
        regroup()
        reload()
        usage.refreshIfOld()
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
        isOpen = false
        showsHidden = false
        lastHidden = nil
        pointedSection = nil
        changeRowFocus { $0.clearPointer() }
        ticker?.cancel()
        ticker = nil
    }

    /// Reads every job again off the main thread.
    ///
    /// - Parameter acknowledged: Whether the user asked for it. The spinner then stays up long enough to see,
    ///   and the footer says "refreshed" for a couple of seconds.
    func reload(acknowledged: Bool = false) {
        guard !isLoading else { return }
        isLoading = true
        isRefreshing = acknowledged
        justRefreshed = false
        let loader = loader
        let started = ContinuousClock.now
        Task {
            let (loaded, logs) = await Task.detached(priority: .userInitiated) {
                let jobs = loader()
                return (jobs, Self.readableLogs(in: jobs))
            }.value
            readableLogs = logs
            if acknowledged { try? await Task.sleep(until: started + .milliseconds(600), clock: .continuous) }
            show(loaded, at: Date())
            isLoading = false
            isRefreshing = false
            guard acknowledged else { return }
            justRefreshed = true
            try? await Task.sleep(for: .seconds(2))
            if !isLoading { justRefreshed = false }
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
        hasLoaded = true
        regroup()
        changeRowFocus { $0.keep(Set(rowOrder)) }
        if let selected = selectedJob {
            selectedJob = loaded.first { $0.id == selected.id }
        }
    }
}

/// The parts of the app, as the header's tabs list them.
enum PartTab: String, CaseIterable {
    case jobs, disk, usage

    /// The tab a page belongs to, or nil for Settings and its pages.
    ///
    /// - Parameter screen: The page.
    init?(_ screen: AppModel.Screen) {
        guard let tab = Self.allCases.first(where: { $0.screen == screen }) else { return nil }
        self = tab
    }

    /// The tab's word.
    var title: String {
        switch self {
        case .jobs: "Jobs"
        case .disk: "Disk"
        case .usage: "Usage"
        }
    }

    /// The page it opens.
    var screen: AppModel.Screen {
        switch self {
        case .jobs: .schedule
        case .disk: .disk
        case .usage: .usage
        }
    }
}

extension AppModel {
    /// The Refresh shortcut and what it does, for the footer.
    var footerRefresh: (keys: String, action: () -> Void) {
        (shortcuts.combo(for: .refresh).display, { self.perform(.refresh) })
    }

    /// Why the Mac is being kept awake and how to stop, for the footer; nil when it may sleep.
    var awakeFooter: (reason: String, turnOff: () -> Void)? {
        keepAwake.footerReason(clock: clock).map { ($0, { self.keepAwake.turnOffActive() }) }
    }

    /// The apps the Choose an app page lists.
    var appPickerList: AppPickerList {
        AppPickerList(
            running: keepAwake.runningApps, dockBundleIDs: appLibrary.dockBundleIDs,
            installed: appLibrary.installed ?? [], chosen: keepAwake.rules.apps, query: appSearchText)
    }

    /// Opens the Choose an app page, ready to search.
    func openAppPicker() {
        appSearchText = ""
        wantsSearchFocus = true
        screen = .chooseApp
    }

    /// Adds an app to those that keep the Mac awake while open; one already there stays as it is.
    ///
    /// - Parameter app: The app.
    func choose(_ app: KeepAwakeApp) {
        guard !keepAwake.rules.apps.contains(where: { $0.bundleIdentifier == app.bundleIdentifier }) else { return }
        keepAwake.rules.apps.append(app)
    }

    /// How a part is doing.
    ///
    /// - Parameter tab: The part.
    /// - Returns: Its tone.
    func tone(of tab: PartTab) -> PartTone {
        switch tab {
        case .jobs: .plain
        case .disk: disk.tone
        case .usage: usage.tone(at: now)
        }
    }
}
