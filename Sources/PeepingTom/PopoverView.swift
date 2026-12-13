import AppKit
import PeepingTomCore
import SwiftUI

/// The popover: what runs next, then everything else by how it starts.
struct PopoverView: View {
    @Bindable var model: AppModel

    var body: some View {
        Group {
            if let job = model.selectedJob {
                JobDetailView(job: job, model: model)
            } else {
                overview
            }
        }
        .frame(width: 360, height: 540)
    }

    private var overview: some View {
        let groups = model.groups
        return VStack(spacing: 0) {
            header(count: groups.count)
            TextField("Search jobs", text: $model.searchText)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            Divider()
            if groups.count == 0 {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        upcomingSection("Next up", groups.nextUp)
                        upcomingSection("Later", groups.later)
                        jobSection("Every so often", groups.interval) { job in
                            TimeText.interval(job.intervalSeconds ?? 0)
                        }
                        jobSection("Always on", groups.alwaysOn) { _ in "on" }
                        jobSection("At login or boot", groups.atLoad) { $0.source.isDaemon ? "boot" : "login" }
                        jobSection("On events", groups.onEvents) { _ in "event" }
                        jobSection("Off", groups.disabled) { _ in "off" }
                    }
                    .padding(12)
                }
            }
            Divider()
            footer
        }
    }

    private func header(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Peeping Tom").font(.title3.weight(.semibold))
                Text("watching \(count) jobs").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Button("Refresh") { model.reload() }
                Toggle("Show Apple's jobs (\(model.appleJobCount))", isOn: $model.showsAppleJobs)
                Divider()
                Button("Quit Peeping Tom") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "line.3.horizontal")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Menu")
        }
        .padding(12)
    }

    @ViewBuilder
    private var emptyState: some View {
        let query = model.searchText.trimmingCharacters(in: .whitespaces)
        VStack(spacing: 6) {
            Text(query.isEmpty ? "Nothing to watch" : "No job matches \u{201C}\(query)\u{201D}")
                .font(.headline)
            Text(
                query.isEmpty
                    ? "No launch agents, daemons or cron jobs were found."
                    : "Search looks at names, labels and commands."
            )
            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        HStack {
            Text("Read-only")
            Spacer()
            if model.isLoading {
                ProgressView().controlSize(.mini)
            }
            Text("updated \(TimeText.clock(model.now, now: model.now, calendar: model.calendar))")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func upcomingSection(_ title: String, _ items: [UpcomingJob]) -> some View {
        if !items.isEmpty {
            SectionView(title: title, count: items.count) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    JobRowView(
                        job: item.job,
                        when: TimeText.clock(item.date, now: model.now, calendar: model.calendar),
                        why: "\(summary(of: item.job)) · \(TimeText.relative(item.date, now: model.now))",
                        isNext: title == "Next up" && index == 0
                    ) { model.selectedJob = item.job }
                }
            }
        }
    }

    @ViewBuilder
    private func jobSection(_ title: String, _ jobs: [Job], when: @escaping (Job) -> String) -> some View {
        if !jobs.isEmpty {
            SectionView(title: title, count: jobs.count) {
                ForEach(jobs) { job in
                    JobRowView(job: job, when: when(job), why: summary(of: job), isNext: false) {
                        model.selectedJob = job
                    }
                }
            }
        }
    }

    /// The trigger that put the job in its group; the detail view lists them all.
    private func summary(of job: Job) -> String {
        if !job.calendarSchedules.isEmpty {
            return job.calendarSchedules.map(\.summary).joined(separator: "; ")
        }
        if let seconds = job.intervalSeconds {
            return Trigger.interval(seconds: seconds).summary
        }
        return job.triggers.map(\.summary).joined(separator: "; ")
    }
}

/// A titled group of rows.
struct SectionView<Content: View>: View {
    let title: String
    let count: Int
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.bottom, 4)
            Divider()
            content
        }
    }
}

/// One job: when, name, why, and its live state.
struct JobRowView: View {
    let job: Job
    let when: String
    let why: String
    let isNext: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                Text(when)
                    .font(.caption.monospacedDigit())
                    .frame(width: 64, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text(job.displayName).lineLimit(1)
                    Text(why).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                StateTagView(job: job)
            }
            .padding(.vertical, 5)
            .padding(.horizontal, 6)
            .background(isNext ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 4))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(job.label)
    }
}

/// A job's live state as shape, word and colour together.
struct StateTagView: View {
    let job: Job

    var body: some View {
        if job.isDisabled {
            tag("off", symbol: "square", color: .secondary)
        } else if job.isLoaded == false {
            tag("not loaded", symbol: "square.dashed", color: .secondary)
        } else if job.status?.isRunning == true {
            tag("running", symbol: "square.fill", color: .green)
        } else if job.lastRunFailed, let status = job.status?.lastExitStatus {
            tag("exit \(status)", symbol: "exclamationmark.triangle.fill", color: .red)
        }
    }

    private func tag(_ word: String, symbol: String, color: Color) -> some View {
        Label(word, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .font(.caption2)
            .foregroundStyle(color)
            .imageScale(.small)
    }
}
