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
        VStack(spacing: 0) {
            PageBar(title: "Job details") { model.back() }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    identity
                    overview
                    if let pid = job.status?.pid {
                        HStack {
                            Text(lastRun).font(Theme.mono(12)).foregroundStyle(Theme.inkMuted)
                            Spacer()
                            DestinationLink(title: "Activity Monitor", help: "Open Activity Monitor") {
                                Self.open(Self.activityMonitor)
                            }
                            .accessibilityHint("Process \(pid)")
                        }
                        .padding(.top, 9)
                    }
                    trigger
                    file("Command", Self.commandText(job)) { EmptyView() }
                    definition
                    ForEach(job.logPaths, id: \.self) { path in
                        file("Log", Self.tilde(path)) {
                            DestinationLink(title: "Console", help: "Open log in Console") { Self.openInConsole(path) }
                                .disabled(!Self.isRegularFile(path))
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.never)
            PopoverFooter(
                isLoading: model.isLoading,
                trailing: (model.justRefreshed ? "refreshed " : "") + Self.clock(model.now, model.calendar),
                emphasizesTrailing: model.justRefreshed)
        }
    }

    private var identity: some View {
        HStack(spacing: 10) {
            BuildingIcon().frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 0) {
                Text(job.displayName).font(Theme.display(26, .semibold)).lineLimit(2)
                Text(job.label).font(Theme.mono(12)).foregroundStyle(Theme.inkMuted).textSelection(.enabled)
                Text(job.source.kind).font(Theme.mono(11)).foregroundStyle(Theme.inkMuted)
            }
        }
        .padding(.vertical, 14)
    }

    /// Next run and status side by side on the panel band.
    private var overview: some View {
        HStack(alignment: .top, spacing: 0) {
            metric("Next run", next.metric) { Text(next.detail).font(Theme.mono(12)).foregroundStyle(Theme.inkMuted) }
                .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle().fill(Theme.line).frame(width: 1)
            metric("Status", status.metric) {
                if let pid = job.status?.pid {
                    Button {
                        copy(pid)
                    } label: {
                        HStack(spacing: 4) {
                            Text("PID \(String(pid))")
                                .overlay(alignment: .bottom) { DottedRule(color: Theme.ink).offset(y: 2) }
                            LineIcon.copy.view
                        }
                        .font(Theme.mono(12))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help("Copy process ID")
                    .accessibilityLabel("Copy process ID \(pid)")
                } else {
                    Text(status.detail).font(Theme.mono(12))
                        .foregroundStyle(job.lastRunFailed ? Theme.failed : Theme.inkMuted)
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

    private func metric<Detail: View>(_ caption: String, _ value: String, @ViewBuilder detail: () -> Detail)
        -> some View
    {
        VStack(alignment: .leading, spacing: 0) {
            Text(caption).font(Theme.mono(12, .semibold))
            Text(value).font(Theme.mono(21, .medium)).frame(minHeight: 30)
            detail()
        }
        .accessibilityElement(children: .combine)
    }

    /// Every trigger in one sentence, the run after next, and the definition's own words on request.
    private var trigger: some View {
        let fires = job.nextFires(after: model.now, count: 2, in: model.calendar)
        return VStack(alignment: .leading, spacing: 0) {
            Text(job.startSummary).font(Theme.mono(13)).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            // An interval's runs can't be placed in time, so the following calendar run would mislead.
            if fires.count == 2, job.intervalSeconds == nil {
                Text(
                    "Following run at \(Self.clock(fires[1], model.calendar)) · "
                        + TimeText.relativeExact(fires[1], now: model.now)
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
                Text(isShown ? "Hide as written" : "Show as written \u{203A}")
                    .font(Theme.mono(12, .medium))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(job.source == .cron ? "The crontab line" : "The launchd keys that start it")
            if isShown {
                Text(source)
                    .font(Theme.mono(12))
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.panel, in: .rect(cornerRadius: Theme.controlRadius))
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var definition: some View {
        if let path = job.path {
            file("Definition", Self.tilde(path)) {
                DestinationLink(title: "Finder", help: "Reveal definition in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
                }
            }
        } else {
            file("Definition", "Your crontab (crontab -l)") { EmptyView() }
        }
    }

    private func file<Action: View>(_ title: String, _ text: String, @ViewBuilder action: () -> Action) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(Theme.mono(13, .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                action()
            }
            Text(text).font(Theme.mono(12)).lineSpacing(2).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private var next: (metric: String, detail: String) {
        if job.intervalComesFirst(after: model.now, in: model.calendar), let seconds = job.intervalSeconds {
            return (TimeText.interval(seconds), "Counted from when it loaded")
        }
        if let date = job.nextFire(after: model.now, in: model.calendar) {
            let relative = TimeText.relativeExact(date, now: model.now)
            return (Self.clock(date, model.calendar), relative.prefix(1).uppercased() + relative.dropFirst())
        }
        if let seconds = job.intervalSeconds {
            return (TimeText.interval(seconds), "Counted from when it loaded")
        }
        return ("Not timed", job.triggers.first?.summary ?? "Never started on its own")
    }

    private var status: (metric: String, detail: String) {
        if job.isDisabled { return ("Off", "Disabled, so it won't run") }
        if job.isLoaded == false { return ("Not loaded", "Won't run until launchd loads it") }
        if job.status?.isRunning == true { return ("Running", "") }
        if job.source == .cron { return ("Scheduled", "Cron keeps no run state") }
        return ("Idle", lastRun)
    }

    /// What the last finished run left. A running job that never exited is on its first run since loading.
    private var lastRun: String {
        switch job.status?.lastExitStatus {
        case nil where job.status?.isRunning == true: "First run since it loaded"
        case nil: "Hasn't run yet"
        case 0: "Last run OK"
        case let code?: "Last run exit \(code)"
        }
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

    private static func isRegularFile(_ path: String) -> Bool {
        let resolved = URL(filePath: path).resolvingSymlinksInPath().path
        let type = try? FileManager.default.attributesOfItem(atPath: resolved)[.type] as? FileAttributeType
        return type == .typeRegular
    }

    /// The command as the user would type it: a cron line's own text, paths in the home folder with `~`.
    private static func commandText(_ job: Job) -> String {
        guard !job.command.isEmpty else { return "No program given" }
        if job.source == .cron, job.command.count == 3, job.command[0] == "/bin/sh" { return job.command[2] }
        return job.command.map(tilde).joined(separator: " ")
    }

    private static func tilde(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }

    private static func clock(_ date: Date, _ calendar: Calendar) -> String {
        TimeText.clock(date, now: date, calendar: calendar)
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
                LineIcon.arrow.view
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

/// The building from the design's job icon: a block with an arched top, one four-pane window and a ground line.
struct BuildingIcon: View {
    var body: some View {
        Canvas { context, size in
            let unit = size.width / 20
            func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color) {
                context.fill(
                    Path(CGRect(x: x * unit, y: y * unit, width: width * unit, height: height * unit)),
                    with: .color(color))
            }
            let block = PathShape(data: "M4 18V5H6V3H16V5H18V18Z", viewBox: CGRect(x: 0, y: 0, width: 20, height: 20))
            context.fill(block.path(in: CGRect(origin: .zero, size: size)), with: .color(Theme.ink))
            rect(7, 7, 8, 9, Theme.ink)
            rect(8, 8, 6, 7, Theme.ground)
            rect(8, 11, 6, 1, Theme.ink)
            rect(11, 8, 1, 7, Theme.ink)
            rect(2, 18, 18, 1, Theme.ink)
        }
        .accessibilityHidden(true)
    }
}
