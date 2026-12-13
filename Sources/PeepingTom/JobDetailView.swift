import AppKit
import PeepingTomCore
import SwiftUI

/// Everything known about one job. Read-only: the only actions reveal or open files.
struct JobDetailView: View {
    let job: Job
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button {
                    model.selectedJob = nil
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .buttonStyle(.borderless)
                .keyboardShortcut(.cancelAction)
                Spacer()
                StateTagView(job: job)
            }
            .padding(12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(job.displayName).font(.title3.weight(.semibold))
                        Text(job.label).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                        Text(job.source.kind).font(.caption).foregroundStyle(.secondary)
                    }
                    field("Starts") {
                        ForEach(Array(job.triggers.enumerated()), id: \.offset) { _, trigger in
                            Text(trigger.summary)
                        }
                    }
                    nextRuns
                    status
                    field("Runs") {
                        Text(job.command.isEmpty ? "No program given" : job.command.joined(separator: " "))
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    definedIn
                    logs
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
        }
    }

    @ViewBuilder
    private var nextRuns: some View {
        let fires = job.nextFires(after: model.now, count: 5, in: model.calendar)
        if !fires.isEmpty {
            field("Next") {
                ForEach(fires, id: \.self) { date in
                    Text(
                        "\(TimeText.clock(date, now: model.now, calendar: model.calendar))  \(TimeText.relative(date, now: model.now))"
                    )
                    .font(.callout.monospacedDigit())
                }
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if let status = job.status {
            field("Now") {
                if let pid = status.pid {
                    Text("Running, process \(pid)")
                } else {
                    Text("Loaded, not running")
                }
                if let exit = status.lastExitStatus {
                    Text(exit == 0 ? "Last run exited cleanly" : "Last run exited with status \(exit)")
                }
            }
        } else if job.source != .cron {
            field("Now") {
                Text(job.source.isDaemon ? "No status (daemons not visible to this user, or not loaded)" : "Not loaded")
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var definedIn: some View {
        if let path = job.path {
            field("Defined in") {
                Text(path).font(.caption.monospaced()).textSelection(.enabled)
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
                }
                .buttonStyle(.link)
            }
        } else {
            field("Defined in") { Text("Your crontab (crontab -l)") }
        }
    }

    @ViewBuilder
    private var logs: some View {
        if !job.logPaths.isEmpty {
            field("Logs") {
                ForEach(job.logPaths, id: \.self) { path in
                    HStack {
                        Text(path).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Open in Console") { Self.openInConsole(path) }
                            .buttonStyle(.link)
                            .disabled(!Self.isRegularFile(path))
                    }
                }
            }
        }
    }

    private static let console = URL(filePath: "/System/Applications/Utilities/Console.app")

    private static func isRegularFile(_ path: String) -> Bool {
        let resolved = URL(filePath: path).resolvingSymlinksInPath().path
        let type = try? FileManager.default.attributesOfItem(atPath: resolved)[.type] as? FileAttributeType
        return type == .typeRegular
    }

    /// Opens a log in Console, never in the file's default app, so nothing is run.
    private static func openInConsole(_ path: String) {
        NSWorkspace.shared.open(
            [URL(filePath: path)], withApplicationAt: console, configuration: NSWorkspace.OpenConfiguration()
        )
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}
