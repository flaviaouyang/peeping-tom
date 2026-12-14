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
        ScrollViewReader { proxy in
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
            }
            .scrollIndicators(.never)
            .onChange(of: model.highlightedJobID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
        .mask(
            LinearGradient(
                stops: [.init(color: .black, location: 0.86), .init(color: .clear, location: 1)],
                startPoint: .top, endPoint: .bottom)
        )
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
                VStack(spacing: 0) {
                    if index > 0 { DottedRule() }
                    Button {
                        model.selectedJob = item.job
                    } label: {
                        JobRow(
                            job: item.job, when: item.when, why: item.why,
                            isNext: item.isNext, isHighlighted: item.job.id == model.highlightedJobID)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item.job.id == model.highlightedJobID ? .isSelected : [])
                    .accessibilityHint("Shows the job's details")
                }
                .id(item.job.id)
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
