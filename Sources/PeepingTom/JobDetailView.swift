import AppKit
import PeepingTomCore
import SwiftUI

/// Everything known about one job: when it runs and its state first, then the technical record.
/// Read-only: the only actions copy a process ID, reveal or open files, or open Activity Monitor.
struct JobDetailView: View {
    let job: Job
    let model: AppModel
    /// Whether the definition's own words show under the trigger sentence.
    private let showsSource: State<Bool>

    /// - Parameters:
    ///   - job: The job.
    ///   - model: The app model.
    ///   - showsSource: Whether the definition's own words start out shown.
    init(job: Job, model: AppModel, showsSource: Bool = false) {
        self.job = job
        self.model = model
        self.showsSource = State(initialValue: showsSource)
    }

    var body: some View {
        let overview = JobOverview(job: job, now: model.now, calendar: model.calendar, clock: model.clock)
        VStack(spacing: 0) {
            PageBar(title: "Job details") {
                model.back()
            } trailing: {
                hideButton
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    identity
                    band(overview)
                    if let pid = job.status?.pid {
                        HStack {
                            Text(overview.lastRun).font(Theme.mono(12)).foregroundStyle(Theme.inkMuted)
                            Spacer()
                            DestinationLink(title: "Activity Monitor", help: "Open Activity Monitor") {
                                Self.open(Self.activityMonitor)
                            }
                            .accessibilityHint("Process \(pid)")
                        }
                        .padding(.top, 9)
                    }
                    trigger(following: overview.followingRun)
                    file("Command", Self.commandText(job)) { EmptyView() }
                    definition
                    ForEach(Array(zip(job.logTitles, job.logPaths)), id: \.1) { title, path in
                        file(title, Self.tilde(path), path: path) {
                            // A log that isn't there, or can't be read, has nothing to open.
                            if model.readableLogs.contains(path) {
                                DestinationLink(title: "Console", help: "Open log in Console") {
                                    Self.openInConsole(path)
                                }
                            } else {
                                Text("File unavailable").font(Theme.mono(11)).foregroundStyle(Theme.inkMuted)
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                // With the last file's own 10 pt, about 18 pt above the footer, as the approved frame leaves.
                .padding(.bottom, 8)
            }
            .scrollIndicators(.never)
            PopoverFooter(
                isLoading: model.isLoading,
                trailing: (model.justRefreshed ? "refreshed " : "") + clock(model.now),
                emphasizesTrailing: model.justRefreshed, refresh: model.footerRefresh)
        }
    }

    /// Hides the job from the schedule, or puts a hidden one back; in the page bar with its word, so it is found
    /// at a glance.
    private var hideButton: some View {
        let isHidden = model.isHidden(job)
        return Button {
            if isHidden { model.putBack(job) } else { model.hide(job) }
        } label: {
            HStack(spacing: 5) {
                (isHidden ? DialIcon.putBack : DialIcon.hide).view
                Text(isHidden ? "Put back" : "Hide").font(Theme.mono(11, .semibold))
            }
        }
        .buttonStyle(IconButtonStyle(isWide: true))
        .help(isHidden ? "Put back in the list" : "Hide from the list")
        .accessibilityHint(isHidden ? "Lists the job again" : "Takes the job off the list; it still runs")
    }

    private var identity: some View {
        HStack(spacing: 10) {
            DialIcon.index.view
            VStack(alignment: .leading, spacing: 0) {
                Text(job.displayName).font(Theme.display(26, .semibold)).lineLimit(2)
                Text(job.label).font(Theme.mono(12)).foregroundStyle(Theme.inkMuted).textSelection(.enabled)
                    .frame(minHeight: 17)
                Text(job.source.kind).font(Theme.mono(11)).foregroundStyle(Theme.inkMuted).frame(minHeight: 16.5)
            }
        }
        .padding(.vertical, 14)
    }

    /// The next run, or a job that won't run's schedule, and its status, side by side on the panel band.
    private func band(_ overview: JobOverview) -> some View {
        HStack(alignment: .top, spacing: 0) {
            metric(overview.schedule) {
                Text(overview.schedule.detail).font(Theme.mono(12)).foregroundStyle(Theme.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(Theme.line).frame(width: 1)
            metric(overview.status) {
                if let pid = job.status?.pid {
                    Button {
                        copy(pid)
                    } label: {
                        HStack(spacing: 4) {
                            Text("PID \(String(pid))")
                                .overlay(alignment: .bottom) { DottedRule(color: Theme.ink).offset(y: 2) }
                            DialIcon.copy.view
                        }
                        .font(Theme.mono(12))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help("Copy process ID")
                    .accessibilityLabel("Copy process ID \(pid)")
                    // A job disabled while it runs says so under its process.
                    if !overview.status.detail.isEmpty {
                        Text(overview.status.detail).font(Theme.mono(12)).foregroundStyle(Theme.inkMuted)
                    }
                } else if overview.showsFailure {
                    HStack(spacing: 4) {
                        DialIcon.failed.view
                        Text(overview.status.detail)
                    }
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.failed)
                } else {
                    Text(overview.status.detail).font(Theme.mono(12)).foregroundStyle(Theme.inkMuted)
                }
            }
            .padding(.leading, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.panel)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
        .padding(.horizontal, -12)
    }

    private func metric<Detail: View>(_ figure: JobOverview.Figure, @ViewBuilder detail: () -> Detail) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Each line as tall as the design's line height, text centred in it.
            Text(figure.caption).font(Theme.mono(12, .semibold)).frame(minHeight: 18)
            Text(figure.value).font(Theme.mono(21, .medium)).frame(minHeight: 30)
            detail().frame(minHeight: 17)
        }
        .accessibilityElement(children: .combine)
    }

    /// Every trigger in one sentence, the run after next, and the definition's own words on request.
    private func trigger(following: Date?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(job.startSummary(model.clock)).font(Theme.mono(13)).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 1.5)
            if let following {
                Text(
                    "Following run \(TimeText.clock(following, now: model.now, calendar: model.calendar, style: model.clock, withTime: true)) · "
                        + TimeText.relativeExact(following, now: model.now)
                )
                .font(Theme.mono(12))
                .foregroundStyle(Theme.inkMuted)
            }
            if let source = job.triggerSource {
                sourceToggle(source)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }

    /// The crontab line or launchd keys, behind a link so they never crowd the plain-English sentence.
    private func sourceToggle(_ source: String) -> some View {
        let isShown = showsSource.wrappedValue
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                showsSource.wrappedValue.toggle()
            } label: {
                HStack(spacing: 4) {
                    Text(isShown ? "Hide as written" : "Show as written")
                    DialIcon.chevron.view.rotationEffect(.degrees(isShown ? 90 : 0))
                }
                .font(Theme.mono(12, .medium))
                .frame(minHeight: 18)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(job.source == .cron ? "The crontab line" : "The launchd keys that start it")
            if isShown {
                // launchd's keys one to a line, as the approved frames set them; a crontab line stays whole.
                Text(job.source == .cron ? source : source.replacingOccurrences(of: "; ", with: "\n"))
                    .font(Theme.mono(11))
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.panel, in: .rect(cornerRadius: Theme.controlRadius))
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var definition: some View {
        if let path = job.path {
            file("Definition", Self.tilde(path), path: path) {
                DestinationLink(title: "Finder", help: "Reveal definition in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
                }
            }
        } else {
            file("Definition", "Your crontab (crontab -l)") { EmptyView() }
        }
    }

    /// A titled field with an action on the right. Given the file's path, the text is that path as shown, set as
    /// ``PathText`` sets it.
    private func file<Action: View>(
        _ title: String, _ text: String, path: String? = nil, @ViewBuilder action: () -> Action
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(Theme.mono(13, .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                action()
            }
            .frame(minHeight: 18)
            Group {
                if let path {
                    PathText(text: text, path: path)
                } else {
                    Text(text).font(Theme.mono(12)).lineSpacing(2).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 0.7)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    /// Copies the process ID after reading the job's state again, so a finished process is never copied.
    private func copy(_ pid: Int) {
        let job = job
        Task {
            let current = await Task.detached { JobCatalog().currentStatus(of: job) }.value
            guard let live = current?.pid else {
                model.reload()
                return
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(String(live), forType: .string)
            if live != pid { model.reload() }
        }
    }

    private static let console = URL(filePath: "/System/Applications/Utilities/Console.app")
    private static let activityMonitor = URL(filePath: "/System/Applications/Utilities/Activity Monitor.app")

    private static func open(_ app: URL) {
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Opens a log in Console, never in the file's default app, so nothing is run.
    private static func openInConsole(_ path: String) {
        NSWorkspace.shared.open(
            [URL(filePath: path)], withApplicationAt: console, configuration: NSWorkspace.OpenConfiguration())
    }

    /// The command as the user would type it: a cron line's own text, paths in the home folder with `~`.
    private static func commandText(_ job: Job) -> String {
        guard !job.command.isEmpty else { return "No program given" }
        if job.source == .cron, job.command.count == 3, job.command[0] == "/bin/sh" { return job.command[2] }
        return job.command.map(tilde).joined(separator: " ")
    }

    private static func tilde(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }

    private func clock(_ date: Date) -> String {
        TimeText.clock(date, now: model.now, calendar: model.calendar, style: model.clock)
    }
}

/// A path as the approved frames set it: whole when it fits, else its folder, then the file's name (see
/// ``PathLines``). Selectable while whole. Once split, selecting across lines would copy a line break, so its
/// context menu and a VoiceOver action copy the full path instead, and VoiceOver reads it once.
private struct PathText: View {
    /// The path as shown, with `~` for the home folder.
    let text: String
    /// The path in full, which copying gives.
    let path: String
    /// Characters that fit on a line, once measured.
    private let columns = State(initialValue: Int?.none)

    /// The width of one character of the path's monospaced face.
    nonisolated private static let advance: CGFloat =
        NSFont(name: "IBMPlexMono-Regular", size: 12).map { ("0" as NSString).size(withAttributes: [.font: $0]).width }
        ?? 7.2

    /// Puts the full path on the pasteboard.
    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
    }

    var body: some View {
        let lines = columns.wrappedValue.map { PathLines.lines(text, columns: $0) } ?? [text]
        Group {
            if lines.count == 1 {
                Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { Text($0.element) }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(text)
                .contextMenu {
                    Button("Copy Path", action: copy)
                }
                .accessibilityAction(named: "Copy Path", copy)
            }
        }
        .font(Theme.mono(12))
        .lineSpacing(2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: Int.self) {
            Int(($0.size.width + 0.01) / Self.advance)
        } action: {
            columns.wrappedValue = $0
        }
    }
}

/// A link that names where it goes, with an arrow: "Finder", "Console", "Activity Monitor".
struct DestinationLink: View {
    let title: String
    let help: String
    let action: () -> Void
    private let isHovered = State(initialValue: false)

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title).underline(isHovered.wrappedValue)
                DialIcon.open.view
            }
            .font(Theme.mono(12, .medium))
            .foregroundStyle(Theme.ink)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered.wrappedValue = $0 }
        .help(help)
    }
}
