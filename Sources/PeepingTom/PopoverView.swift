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
            case .noMatches(let query):
                Notice(
                    title: "No matches for \u{201C}\(query)\u{201D}",
                    detail: "Search checks job names, labels and commands."
                ) {
                    DottedLink(title: "Clear search") {
                        model.searchText = ""
                        model.wantsSearchFocus = true
                    }
                }
            }
            PopoverFooter(
                isLoading: model.isLoading,
                trailing: "\(model.justRefreshed ? "refreshed" : "updated") "
                    + TimeText.clock(model.now, now: model.now, calendar: model.calendar, style: model.clock),
                emphasizesTrailing: model.justRefreshed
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
                upcomingSection("Next up", groups.nextUp, marksNext: true)
                upcomingSection("Later", groups.later, marksNext: false)
                section("Every so often", groups.interval) { TimeText.interval($0.intervalSeconds ?? 0) }
                section("Always on", groups.alwaysOn) { _ in "on" }
                section("At login or boot", groups.atLoad) { $0.source.isDaemon ? "boot" : "login" }
                section("On events", groups.onEvents) { _ in "event" }
                section(
                    "Off", groups.disabled,
                    note: "These won\u{2019}t run: each is disabled, or installed but not loaded by launchd."
                ) { _ in "off" }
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
            for: row.minY...row.maxY, isFirst: id == model.groups.ordered.first?.id,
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

    @ViewBuilder
    private func upcomingSection(_ title: String, _ items: [UpcomingJob], marksNext: Bool) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle(title: title, count: items.count)
                rows(
                    items.enumerated().map { index, item in
                        let labels = TimeText.row(
                            item.date, now: model.now, calendar: model.calendar, style: model.clock)
                        let why = "\(Self.reason(item.job, clock: model.clock)) · \(labels.relative)"
                        return (item.job, labels.when, why, marksNext && index == 0)
                    })
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ jobs: [Job], note: String? = nil, when: (Job) -> String) -> some View {
        if !jobs.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle(title: title, count: jobs.count)
                if let note {
                    Text(note).font(Theme.mono(11)).foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 2)
                }
                rows(jobs.map { ($0, when($0), Self.reason($0, clock: model.clock), false) })
            }
        }
    }

    /// Rows with dotted rules between them.
    private func rows(_ items: [(job: Job, when: String, why: String, isNext: Bool)]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.job.id) { index, item in
                if index > 0 { DottedRule() }
                ScheduleRow(
                    model: model, job: item.job, when: item.when, why: item.why, isNext: item.isNext,
                    spokenRow: $spokenRow
                ) { frame in
                    layout.wrappedValue.rows[item.job.id] = frame
                    revealPendingRow()
                }
            }
        }
    }

    /// The timed triggers, or else every trigger, as they read mid-sentence for the row; the detail page lists them all.
    private static func reason(_ job: Job, clock: ClockStyle) -> String {
        let interval = job.intervalSeconds.map { [Trigger.interval(seconds: $0).summary()] } ?? []
        let timed = job.describedCalendarSchedules.map { $0.summary(clock) } + interval
        return (timed.isEmpty ? job.triggers.map { $0.summary(clock) } : timed)
            .map(\.midSentence)
            .joined(separator: "; ")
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
    let why: String
    let isNext: Bool
    var spokenRow: AccessibilityFocusState<String?>.Binding
    /// Called with the row's frame in ``content`` whenever it changes.
    let onFrame: (CGRect) -> Void

    var body: some View {
        let id = job.id
        let isFocused = id == model.keyboardRow
        Button {
            model.selectedJob = job
        } label: {
            JobRow(
                job: job, when: when, why: why, isNext: isNext, isPointed: id == model.pointerRow,
                isFocused: isFocused)
        }
        .buttonStyle(.plain)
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
        .accessibilityFocused(spokenRow, equals: id)
    }
}

/// The definition's own words for the row the pointer rests on, below the row or above it near the bottom. Its
/// own view, so the tip appearing redraws only itself.
private struct SourceTipOverlay: View {
    let model: AppModel
    let layout: ListLayout

    var body: some View {
        if let id = model.sourceTipJobID, id == model.pointerRow,
            let source = model.groups.ordered.first(where: { $0.id == id })?.triggerSource,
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
