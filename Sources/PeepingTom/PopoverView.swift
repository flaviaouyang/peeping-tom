import AppKit
import PeepingTomCore
import SwiftUI

/// The popover: the schedule, or one job's details.
struct PopoverView: View {
    @Bindable var model: AppModel
    /// Opens job details with the definition's own words shown, for snapshots.
    var showsSource = false
    /// Holds the scene at one moment, for snapshots.
    var sceneMoment: SceneMoment?

    var body: some View {
        Group {
            if let job = model.selectedJob {
                JobDetailView(job: job, model: model, showsSource: showsSource)
            } else {
                switch model.screen {
                case .schedule: ScheduleView(model: model, sceneMoment: sceneMoment)
                case .settings: SettingsView(model: model, sceneMoment: sceneMoment)
                case .shortcuts: ShortcutsView(model: model)
                case .appearance: AppearanceView(model: model)
                }
            }
        }
        .frame(width: model.popoverSize.width, height: model.popoverSize.height)
        .overlay(alignment: model.sizing.gripOnLeft ? .bottomLeading : .bottomTrailing) {
            ResizeGrip(model: model)
        }
        .background(Theme.ground)
        .foregroundStyle(Theme.ink)
        // Theme colours read the palette choice as they resolve; a new identity makes every one resolve again.
        .id(Theme.palettes.choice)
    }
}

/// What runs next, then everything else by how it starts.
struct ScheduleView: View {
    @Bindable var model: AppModel
    var sceneMoment: SceneMoment?
    /// Where the list is scrolled; set to bring the keyboard's row into view.
    private let scroll = State(initialValue: ScrollPosition(edge: .top))
    /// Row frames and scroll geometry; the list's body never reads them, so scrolling doesn't redraw it.
    private let layout = State(initialValue: ListLayout())
    @AccessibilityFocusState private var spokenRow: String?

    /// Height of the fade over the bottom of the list, as in the approved interaction frames.
    private static let fade: CGFloat = 8
    private static let reveal = RowReveal(fade: fade)

    var body: some View {
        let groups = model.groups
        let content = model.scheduleContent
        VStack(spacing: 0) {
            header(badge: content == .loading ? "All jobs" : groups.count == 1 ? "1 job" : "\(groups.count) jobs")
            ReadingRoomView(
                character: model.character, activity: model.activity,
                moment: sceneMoment ?? (model.isOpen ? nil : SceneMoment())
            )
            .padding(.horizontal, 12)
            SearchField(text: $model.searchText, wantsFocus: $model.wantsSearchFocus)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            Rectangle().fill(Theme.line).frame(height: 1)
            switch content {
            case .list: list(groups)
            case .loading:
                Notice(title: "Reading job definitions\u{2026}", detail: "Launch agents, daemons and cron jobs") {
                    EmptyView()
                }
            case .empty:
                Notice(title: "Nothing to watch", detail: "No launch agents, daemons or cron jobs were found.") {
                    DottedLink(title: "Refresh") { model.perform(.refresh) }
                        .help("Read every job again (\(model.shortcuts.combo(for: .refresh).display))")
                }
            case .onlyHidden:
                Notice(title: "Nothing to watch", detail: "Only Apple\u{2019}s jobs were found.") {
                    DottedLink(title: "Show Apple\u{2019}s jobs") { model.showsAppleJobs = true }
                }
            case .noMatches(let query, let hidden):
                Notice(
                    title: "No matches for \u{201C}\(query)\u{201D}",
                    detail: hidden == 0
                        ? "Search checks job names, labels and commands."
                        : hidden == 1
                            ? "1 hidden job matches your search." : "\(hidden) hidden jobs match your search."
                ) {
                    HStack(spacing: 22) {
                        if hidden > 0 { DottedLink(title: "Show hidden") { model.showsHidden = true } }
                        DottedLink(title: "Clear search") {
                            model.searchText = ""
                            model.wantsSearchFocus = true
                        }
                    }
                }
            }
            PopoverFooter(
                isLoading: model.isLoading,
                trailing: "\(model.justRefreshed ? "refreshed" : "updated") "
                    + TimeText.clock(model.now, now: model.now, calendar: model.calendar, style: model.clock),
                emphasizesTrailing: model.justRefreshed,
                // A refresh the user asks for shows its spinner instead; the minute's own scan leaves Undo be.
                undo: model.isRefreshing ? nil : model.lastHidden.map { ($0.text, { model.undoHide() }) }
            )
        }
    }

    /// The title and settings, then a badge with the number of jobs and the date.
    private func header(badge: String) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text("Peeping Tom").font(Theme.display(26, .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                settingsButton
            }
            HStack {
                Text(badge)
                    .foregroundStyle(Theme.ground)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1)
                    .background(Theme.ink, in: .rect(cornerRadius: Theme.controlRadius))
                Spacer()
                HStack(spacing: 7) {
                    DialIcon.calendar.view
                    Text(Self.dateLabel(model.now, calendar: model.calendar))
                }
            }
            .font(Theme.mono(14, .medium))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    private var settingsButton: some View {
        Button {
            model.perform(.settings)
        } label: {
            DialIcon.settings.view
        }
        .buttonStyle(IconButtonStyle())
        .help("Settings (\(model.shortcuts.combo(for: .settings).display))")
        .accessibilityLabel("Settings")
    }

    private func list(_ groups: JobGroups) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(JobSection.allCases, id: \.self) { section in
                    let sectionRows = entries(section, in: groups, marksNext: true)
                    if !sectionRows.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            SectionHeading(model: model, section: section, count: sectionRows.count)
                            if section == .off { Self.offNote }
                            rows(sectionRows)
                        }
                    }
                }
                hiddenList
            }
            .padding(.top, 10)
            .padding(.horizontal, 12)
            .padding(.bottom, 44)
            .coordinateSpace(.named(ScheduleRow.content))
        }
        .scrollIndicators(.never)
        .scrollPosition(scroll.projectedValue)
        .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { old, new in
            layout.wrappedValue.geometry = new
            // Any scroll, by wheel, bar or key, hides the pointer's row and its tip, which don't follow the list.
            if new.contentOffset.y != old.contentOffset.y { model.listDidScroll() }
            revealPendingRow()
        }
        .onChange(of: model.keyboardMoves) {
            guard let id = model.keyboardRow else { return }
            spokenRow = id
            bringIntoView(id)
        }
        .onChange(of: model.showsHidden) {
            // The Hidden list opens below the line that opened it, at the end of the schedule.
            if model.showsHidden { scroll.wrappedValue.scrollTo(edge: .bottom) }
        }
        .onAppear {
            // Back from a job or Settings the list starts at the top; show the picked row again.
            layout.wrappedValue.pendingRow = model.keyboardRow
            revealPendingRow()
        }
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Self.fade)
            }
        }
        .overlay { SourceTipOverlay(model: model, layout: layout.wrappedValue) }
    }

    /// Scrolls just enough to show a row whole, clear of the top edge and of the fade.
    private func bringIntoView(_ id: String) {
        guard let row = layout.wrappedValue.rows[id], let geometry = layout.wrappedValue.geometry else { return }
        let target = Self.reveal.offset(
            for: row.minY...row.maxY, isFirst: id == model.rowOrder.first,
            offset: geometry.contentOffset.y, viewport: geometry.containerSize.height,
            content: geometry.contentSize.height)
        if let target { scroll.wrappedValue.scrollTo(y: target) }
    }

    /// Brings the row picked before the list reappeared into view, once its frame and the list's are known.
    private func revealPendingRow() {
        let layout = layout.wrappedValue
        guard let id = layout.pendingRow, layout.rows[id] != nil, layout.geometry != nil else { return }
        layout.pendingRow = nil
        bringIntoView(id)
    }

    private static var offNote: some View {
        Text("These won\u{2019}t run: each is disabled, or installed but not loaded by launchd.")
            .font(Theme.mono(11)).foregroundStyle(Theme.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 2)
    }

    /// A row's job with its words: when, the line of detail, and whether it is the next job to run.
    private typealias RowEntry = (job: Job, when: String, detail: String, isNext: Bool)

    /// The rows of one section of some groups, with the words that section gives them.
    private func entries(_ section: JobSection, in groups: JobGroups, marksNext: Bool) -> [RowEntry] {
        func upcoming(_ items: [UpcomingJob], marksFirst: Bool) -> [RowEntry] {
            items.enumerated().map { index, item in
                let labels = TimeText.row(item.date, now: model.now, calendar: model.calendar, style: model.clock)
                return (item.job, labels.when, item.job.rowDetail(due: labels.relative), marksFirst && index == 0)
            }
        }
        func untimed(_ jobs: [Job], showsTrigger: Bool = false, when: (Job) -> String) -> [RowEntry] {
            jobs.map { job in
                let detail =
                    showsTrigger ? job.startSummary(model.clock).midSentence : job.rowDetail(clock: model.clock)
                return (job, when(job), detail, false)
            }
        }
        return switch section {
        case .nextUp: upcoming(groups.nextUp, marksFirst: marksNext)
        case .later: upcoming(groups.later, marksFirst: false)
        case .interval: untimed(groups.interval) { TimeText.interval($0.intervalSeconds ?? 0) }
        case .alwaysOn: untimed(groups.alwaysOn) { _ in "on" }
        case .atLoad: untimed(groups.atLoad) { $0.source.isDaemon ? "boot" : "login" }
        case .onEvents: untimed(groups.onEvents, showsTrigger: true) { _ in "event" }
        case .off: untimed(groups.disabled, showsTrigger: true) { _ in "off" }
        }
    }

    /// The end of the schedule once something is hidden: a line that says how many jobs are, which opens the
    /// Hidden list in its place, where each section and job has an eye that puts it back.
    @ViewBuilder
    private var hiddenList: some View {
        let hidden = model.hiddenList
        if hidden.hasHidden {
            if model.showsHidden {
                VStack(alignment: .leading, spacing: 4) {
                    SectionTitle(title: "Hidden") {
                        Button {
                            model.showsHidden = false
                        } label: {
                            HiddenToggle(title: "Hide again", isOpen: true)
                        }
                        .buttonStyle(.plain)
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(hidden.hiddenSections.enumerated()), id: \.element.id) { index, item in
                            if index > 0 { DottedRule() }
                            HiddenSectionRow(item: item) { model.putBack(item.section) }
                        }
                        let hiddenRows = JobSection.allCases.flatMap {
                            entries($0, in: hidden.hiddenJobs, marksNext: false)
                        }
                        if !hidden.hiddenSections.isEmpty, !hiddenRows.isEmpty { DottedRule() }
                        rows(hiddenRows, areHidden: true)
                    }
                }
            } else {
                HiddenSummary(
                    count: hidden.hiddenCount, sections: hidden.hiddenSections.count,
                    isSearching: !model.searchText.trimmingCharacters(in: .whitespaces).isEmpty
                ) {
                    model.showsHidden = true
                }
            }
        }
    }

    /// Rows with dotted rules between them.
    private func rows(_ items: [RowEntry], areHidden: Bool = false) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.job.id) { index, item in
                if index > 0 { DottedRule() }
                ScheduleRow(
                    model: model, job: item.job, when: item.when, detail: item.detail, isNext: item.isNext,
                    isHidden: areHidden, spokenRow: $spokenRow
                ) { frame in
                    layout.wrappedValue.rows[item.job.id] = frame
                    revealPendingRow()
                }
            }
        }
    }

    /// "Sat 13 Dec", in the Gregorian calendar whatever the user's.
    private static func dateLabel(_ date: Date, calendar: Calendar) -> String {
        date.formatted(
            Date.FormatStyle(
                locale: Locale(identifier: "en_GB"), calendar: Calendar(identifier: .gregorian),
                timeZone: calendar.timeZone
            )
            .weekday(.abbreviated).day(.defaultDigits).month(.abbreviated))
    }
}

/// One schedule row as a button. It reads the pointer's and the keyboard's rows itself, so a hover redraws the
/// rows and not the whole schedule.
private struct ScheduleRow: View {
    /// The scrolled content's coordinate space, where rows report their frames.
    nonisolated static let content = "ScheduleContent"

    let model: AppModel
    let job: Job
    let when: String
    let detail: String
    let isNext: Bool
    /// In the Hidden list, where the row is muted and always shows the eye that puts it back.
    let isHidden: Bool
    var spokenRow: AccessibilityFocusState<String?>.Binding
    /// Called with the row's frame in ``content`` whenever it changes.
    let onFrame: (CGRect) -> Void

    var body: some View {
        let id = job.id
        let isFocused = id == model.keyboardRow
        let isPointed = id == model.pointerRow
        let change = { isHidden ? model.putBack(job) : model.hide(job) }
        Button {
            model.selectedJob = job
        } label: {
            JobRow(
                job: job, when: when, detail: detail, isNext: isNext, isPointed: isPointed, isFocused: isFocused,
                hasButtonSlot: isHidden || isPointed || isFocused, isHidden: isHidden)
        }
        .buttonStyle(.plain)
        .overlayPreferenceValue(RowButtonSlot.self) { slot in
            GeometryReader { proxy in
                if let slot {
                    ListEyeButton(putsBack: isHidden, action: change)
                        .foregroundStyle(isNext ? Theme.accentInk : Theme.ink)
                        .onHover { model.pointerOnRowButton($0) }
                        // The row offers the same as a named action; one stop for VoiceOver, not two.
                        .accessibilityHidden(true)
                        .position(x: proxy[slot].midX, y: proxy[slot].midY)
                }
            }
        }
        .onContinuousHover { phase in
            if case .active = phase {
                model.pointer(over: id, isInside: true)
            } else {
                model.pointer(over: id, isInside: false)
            }
        }
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .named(Self.content))
        } action: {
            onFrame($0)
        }
        .accessibilityAddTraits(isFocused ? .isSelected : [])
        .accessibilityHint("Shows the job's details")
        .accessibilityAction(named: isHidden ? "Put back in the list" : "Hide from the list", change)
        .accessibilityFocused(spokenRow, equals: id)
    }
}

/// A section's heading with its count and, under the pointer, the eye that hides the section. It reads the
/// pointer's section itself, so a hover redraws the headings and not the whole schedule.
private struct SectionHeading: View {
    let model: AppModel
    let section: JobSection
    let count: Int

    var body: some View {
        SectionTitle(title: section.title) {
            if model.pointedSection == section {
                ListEyeButton(putsBack: false) { model.hide(section) }
                    .frame(height: 12)
            }
            SectionCount(count: count)
        }
        .contentShape(.rect)
        .onHover { isInside in
            if isInside {
                model.pointedSection = section
            } else if model.pointedSection == section {
                model.pointedSection = nil
            }
        }
        .accessibilityAction(named: "Hide from the list") { model.hide(section) }
    }
}

/// "Show hidden" or "Hide again" with a chevron: opens and closes the Hidden list. Words, unlike the eyes,
/// since it only folds the list and puts nothing back.
private struct HiddenToggle: View {
    let title: String
    let isOpen: Bool

    var body: some View {
        HStack(spacing: 5) {
            Text(title).font(Theme.mono(12, .semibold))
            DialIcon.chevron.view.rotationEffect(.degrees(isOpen ? 90 : 0))
        }
        .foregroundStyle(Theme.ink)
        .contentShape(.rect)
    }
}

/// The schedule's last line while the Hidden list is closed: how many jobs are hidden, and the way to them.
private struct HiddenSummary: View {
    let count: Int
    let sections: Int
    /// Whether a search is on, when the count is only of the hidden jobs that match it.
    let isSearching: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(text).font(Theme.mono(11)).foregroundStyle(Theme.inkMuted)
                Spacer()
                HiddenToggle(title: "Show hidden", isOpen: false)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 8)
            .background(Theme.panel)
            .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    /// "4 jobs hidden", or when the hidden sections hold no jobs, "1 section hidden".
    private var text: String {
        if count == 0 { return sections == 1 ? "1 section hidden" : "\(sections) sections hidden" }
        if isSearching { return count == 1 ? "1 hidden job matches" : "\(count) hidden jobs match" }
        return count == 1 ? "1 job hidden" : "\(count) jobs hidden"
    }
}

/// A section hidden whole, in the Hidden list: its name, how many jobs it holds, and the eye that puts it back.
private struct HiddenSectionRow: View {
    let item: HiddenSection
    let putBack: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("Section").font(Theme.mono(11)).frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.section.title).font(Theme.display(14, italic: false))
                Text(item.jobCount == 1 ? "1 job" : "\(item.jobCount) jobs").font(Theme.mono(11))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ListEyeButton(putsBack: true, action: putBack).foregroundStyle(Theme.ink).frame(width: 22, height: 16)
        }
        .foregroundStyle(Theme.inkMuted)
        .padding(6)
        .accessibilityElement(children: .combine)
    }
}

/// The definition's own words for the row the pointer rests on, below the row or above it near the bottom. Its
/// own view, so the tip appearing redraws only itself.
private struct SourceTipOverlay: View {
    let model: AppModel
    let layout: ListLayout

    var body: some View {
        if let id = model.sourceTipJobID, id == model.pointerRow,
            let source = model.rowJob(id)?.triggerSource,
            let row = layout.rows[id]
        {
            let offset = layout.geometry?.contentOffset.y ?? 0
            TipLayout(row: row.offsetBy(dx: 0, dy: -offset)) {
                SourceTip(text: source)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Where the schedule's rows sit in the scrolled content, and how far it is scrolled. Held in view state and read
/// only by callbacks and the source tip, so recording them redraws at most the tip, and only while it shows: a
/// tip that appears before the rows are measured, as when the list is rebuilt, then still finds its row.
@Observable
private final class ListLayout {
    var rows: [String: CGRect] = [:]
    var geometry: ScrollGeometry?
    /// A row to bring into view once its frame and the list's geometry are known.
    @ObservationIgnored var pendingRow: String?
}

/// Places one tip at a row's leading edge, below the row or, near the bottom of the list, above it; a tip too
/// tall for either side is cut to fit.
private struct TipLayout: Layout {
    /// The row, in the list's visible coordinates.
    let row: CGRect

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let tip = subviews.first else { return }
        let height = tip.sizeThatFits(ProposedViewSize(width: row.width, height: nil)).height
        let placement = TipPlacement(row: row.minY...row.maxY, height: height, bottom: bounds.height)
        tip.place(
            at: CGPoint(x: bounds.minX + row.minX, y: bounds.minY + placement.top),
            proposal: ProposedViewSize(width: row.width, height: placement.height))
    }
}
