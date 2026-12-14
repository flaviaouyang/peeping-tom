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
    /// Row frames and scroll geometry, kept out of observation so scrolling doesn't redraw the list.
    private let layout = State(initialValue: ListLayout())
    /// The list's visible height, which sizes the room below the last row.
    private let viewport = State(initialValue: CGFloat(0))
    @AccessibilityFocusState private var spokenRow: String?

    /// Where the list starts to fade, as a share of its visible height.
    private static let fadeStart: CGFloat = 0.86
    private static let content = "ScheduleContent"

    var body: some View {
        let groups = model.groups
        VStack(spacing: 0) {
            header(count: groups.count)
            ReadingRoomView(
                character: model.character, activity: model.activity,
                moment: sceneMoment ?? (model.isOpen ? nil : SceneMoment())
            )
            .padding(.horizontal, 12)
            SearchField(text: $model.searchText, wantsFocus: $model.wantsSearchFocus)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            Rectangle().fill(Theme.line).frame(height: 1)
            if groups.count == 0 {
                emptyState
            } else {
                list(groups)
            }
            PopoverFooter(
                isLoading: model.isLoading,
                trailing: "\(model.justRefreshed ? "refreshed" : "updated") "
                    + TimeText.clock(model.now, now: model.now, calendar: model.calendar),
                emphasizesTrailing: model.justRefreshed
            )
        }
    }

    private func header(count: Int) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text("Peeping Tom").font(Theme.display(26, .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                settingsButton
            }
            HStack {
                Text(count == 1 ? "1 job" : "\(count) jobs")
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
        let reveal = RowReveal(fade: viewport.wrappedValue * (1 - Self.fadeStart))
        let firstID = groups.ordered.first?.id
        return ScrollView {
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
            // Room for the last row to rise clear of the fade.
            .padding(.bottom, max(44, reveal.fade + reveal.clearance))
            .coordinateSpace(.named(Self.content))
        }
        .scrollIndicators(.never)
        .scrollPosition(scroll.projectedValue)
        .onScrollGeometryChange(for: ScrollGeometry.self, of: { $0 }) { old, new in
            layout.wrappedValue.geometry = new
            if new.containerSize.height != viewport.wrappedValue { viewport.wrappedValue = new.containerSize.height }
            // Any scroll, by wheel, bar or key, hides the pointer's row and its tip, which don't follow the list.
            if new.contentOffset.y != old.contentOffset.y { model.listDidScroll() }
        }
        .onChange(of: model.rowFocus.keyboard) { _, id in
            guard let id else { return }
            spokenRow = id
            bringIntoView(id, isFirst: id == firstID, by: reveal)
        }
        .mask(
            LinearGradient(
                stops: [.init(color: .black, location: Self.fadeStart), .init(color: .clear, location: 1)],
                startPoint: .top, endPoint: .bottom)
        )
        .overlay { sourceTip(groups) }
    }

    /// Scrolls just enough to show the keyboard's row whole, clear of the top edge and of the fade.
    private func bringIntoView(_ id: String, isFirst: Bool, by reveal: RowReveal) {
        guard let row = layout.wrappedValue.rows[id], let geometry = layout.wrappedValue.geometry else { return }
        let target = reveal.offset(
            for: row.minY...row.maxY, isFirst: isFirst, offset: geometry.contentOffset.y,
            viewport: geometry.containerSize.height, content: geometry.contentSize.height)
        if let target { scroll.wrappedValue.scrollTo(y: target) }
    }

    /// The definition's own words for the row the pointer rests on, below the row or above it near the bottom.
    @ViewBuilder
    private func sourceTip(_ groups: JobGroups) -> some View {
        if let id = model.sourceTipJobID, id == model.rowFocus.pointer,
            let source = groups.ordered.first(where: { $0.id == id })?.triggerSource,
            let row = layout.wrappedValue.rows[id]
        {
            let offset = layout.wrappedValue.geometry?.contentOffset.y ?? 0
            TipLayout(row: row.offsetBy(dx: 0, dy: -offset)) {
                SourceTip(text: source)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        let query = model.searchText.trimmingCharacters(in: .whitespaces)
        VStack(spacing: 6) {
            Text(query.isEmpty ? "Nothing to watch" : "No job matches \u{201C}\(query)\u{201D}")
                .font(Theme.display(18))
            Text(
                query.isEmpty
                    ? "No launch agents, daemons or cron jobs were found."
                    : "Search looks at names, labels and commands."
            )
            .font(Theme.mono(11))
            .foregroundStyle(Theme.inkMuted)
            .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func upcomingSection(_ title: String, _ items: [UpcomingJob], marksNext: Bool) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                SectionTitle(title: title, count: items.count)
                rows(
                    items.enumerated().map { index, item in
                        let labels = TimeText.row(item.date, now: model.now, calendar: model.calendar)
                        let why = "\(Self.reason(item.job)) · \(labels.relative)"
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
                rows(jobs.map { ($0, when($0), Self.reason($0), false) })
            }
        }
    }

    /// Rows with dotted rules between them.
    private func rows(_ items: [(job: Job, when: String, why: String, isNext: Bool)]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.job.id) { index, item in
                let id = item.job.id
                let isFocused = id == model.rowFocus.keyboard
                if index > 0 { DottedRule() }
                Button {
                    model.selectedJob = item.job
                } label: {
                    JobRow(
                        job: item.job, when: item.when, why: item.why, isNext: item.isNext,
                        isPointed: id == model.rowFocus.pointer, isFocused: isFocused)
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
                    layout.wrappedValue.rows[id] = $0
                }
                .accessibilityAddTraits(isFocused ? .isSelected : [])
                .accessibilityHint("Shows the job's details")
                .accessibilityFocused($spokenRow, equals: id)
            }
        }
    }

    /// The timed triggers, or else every trigger, in lower case for the row; the detail page lists them all.
    private static func reason(_ job: Job) -> String {
        let interval = job.intervalSeconds.map { [Trigger.interval(seconds: $0).summary] } ?? []
        let timed = job.describedCalendarSchedules.map(\.summary) + interval
        return (timed.isEmpty ? job.triggers.map(\.summary) : timed)
            .map { $0.prefix(1).lowercased() + $0.dropFirst() }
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

/// Where the schedule's rows sit in the scrolled content, and how far it is scrolled. A reference type held in
/// view state, so recording them never redraws the list.
private final class ListLayout {
    var rows: [String: CGRect] = [:]
    var geometry: ScrollGeometry?
}

/// Places one tip at a row's leading edge, below the row or, near the bottom of the list, above it.
private struct TipLayout: Layout {
    /// The row, in the list's visible coordinates.
    let row: CGRect

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let tip = subviews.first else { return }
        let fitting = ProposedViewSize(width: row.width, height: nil)
        let height = tip.sizeThatFits(fitting).height
        let top = TipPlacement.top(for: row.minY...row.maxY, height: height, bottom: bounds.height)
        tip.place(at: CGPoint(x: bounds.minX + row.minX, y: bounds.minY + top), proposal: fitting)
    }
}
