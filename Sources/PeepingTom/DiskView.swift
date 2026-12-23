import PeepingTomCore
import SwiftUI

/// The Disk page: what was written to the SSD in the last day, or a way to turn that on.
struct DiskView: View {
    let model: AppModel
    var sceneMoment: SceneMoment?

    var body: some View {
        let disk = model.disk
        VStack(spacing: 0) {
            PopoverHeader(model: model)
            if disk.isOn {
                Rectangle().fill(Theme.line).frame(height: 1)
                switch disk.state {
                case .collecting:
                    Notice(
                        title: "Watching the disk\u{2026}",
                        detail: "Amounts show after the second check, within 5 minutes."
                    ) { EmptyView() }
                case .ready(let summary):
                    DiskDay(summary: summary, calendar: model.calendar, clock: model.clock)
                case .unreadable:
                    Notice(
                        title: "Can\u{2019}t read the disk",
                        detail: "macOS didn\u{2019}t say how much was written. The next try is within 5 minutes."
                    ) {
                        DottedLink(title: "Try again") { model.perform(.refresh) }
                    }
                }
            } else {
                PartOff(
                    model: model, sceneMoment: sceneMoment, title: "Disk is off",
                    detail: "When it\u{2019}s on, Peeping Tom shows how much is written to your SSD and tells you when "
                        + "it\u{2019}s far more than usual."
                ) {
                    Button("Turn on Disk") { disk.setOn(true) }.buttonStyle(OutlineButtonStyle())
                }
            }
            PopoverFooter(
                isLoading: disk.isRefreshing, trailing: updated, emphasizesTrailing: disk.justRefreshed)
        }
    }

    /// "updated 08:52", or "tried 08:52" after a failed reading; empty while Disk is off or not read yet.
    private var updated: String {
        guard model.disk.isOn, let date = model.disk.checkedAt else { return "" }
        let time = DiskText.time(date, calendar: model.calendar, style: model.clock)
        if model.disk.state == .unreadable { return "tried \(time)" }
        return "\(model.disk.justRefreshed ? "refreshed" : "updated") \(time)"
    }
}

/// The Usage page's place until Usage is built.
struct UsageView: View {
    let model: AppModel
    var sceneMoment: SceneMoment?

    var body: some View {
        VStack(spacing: 0) {
            PopoverHeader(model: model)
            PartOff(
                model: model, sceneMoment: sceneMoment, title: "Usage is off",
                detail: "This version can\u{2019}t show it yet."
            ) { EmptyView() }
            PopoverFooter(isLoading: false, trailing: "")
        }
    }
}

/// A part that is off: the reading room, what the part would show, and a button to turn it on.
private struct PartOff<Action: View>: View {
    let model: AppModel
    var sceneMoment: SceneMoment?
    let title: String
    let detail: String
    @ViewBuilder let action: Action

    var body: some View {
        VStack(spacing: 0) {
            ReadingRoomView(
                character: model.character, activity: model.activity,
                moment: sceneMoment ?? (model.isOpen ? nil : SceneMoment())
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            Rectangle().fill(Theme.line).frame(height: 1)
            VStack(spacing: 12) {
                Text(title).font(Theme.display(26, .semibold)).frame(height: 31).accessibilityAddTraits(.isHeader)
                Text(detail).font(Theme.mono(13)).lineSpacing(3).frame(maxWidth: 296)
                    .fixedSize(horizontal: false, vertical: true)
                action.padding(.top, 4)
            }
            .multilineTextAlignment(.center)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The last day of writes: what stands out, the two meters, the hours and the programs that wrote the most.
private struct DiskDay: View {
    let summary: DiskSummary
    let calendar: Calendar
    let clock: ClockStyle

    /// Height of the fade over the bottom of the page, as on the schedule.
    private static let fade: CGFloat = 8

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let spike = summary.spike {
                    SpikeHead(
                        title: DiskText.title(spike),
                        detail: DiskText.detail(spike, in: summary, calendar: calendar, style: clock)
                    )
                    .padding(.bottom, 10)
                    CauseCard(cause: DiskText.cause(spike)).padding(.bottom, 10)
                } else {
                    Text("Nothing unusual").font(Theme.display(26, .semibold)).frame(height: 31)
                        .accessibilityAddTraits(.isHeader)
                    Text("SSD writes, checked every 5 minutes").font(Theme.mono(12)).frame(height: 17)
                        .foregroundStyle(Theme.inkMuted)
                        .padding(.bottom, 11)
                }
                HStack(spacing: 10) {
                    DiskMeter(
                        title: "Last hour", bytes: summary.hourBytes, limit: .diskHour,
                        isOver: summary.exceeded.contains(.diskHour))
                    DiskMeter(
                        title: "Last 24 hours", bytes: summary.dayBytes, limit: .diskDay,
                        isOver: summary.exceeded.contains(.diskDay))
                }
                SectionTitle(title: "Hour by hour") {
                    if let busiest = summary.busiestHour { note("busiest hour \(DiskText.size(busiest.bytes))") }
                }
                .padding(.top, 11)
                HourChart(chart: DiskChart(summary, calendar: calendar, style: clock))
                    .padding(.top, 8)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(chartLabel)
                writers
            }
            .padding(.top, 8)
            .padding(.horizontal, 12)
            .padding(.bottom, 20)
            .pageColumn()
        }
        .scrollIndicators(.never)
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Self.fade)
            }
        }
    }

    /// The programs that wrote the most, then what no program accounts for.
    @ViewBuilder private var writers: some View {
        let hasUnnamed = summary.unnamedBytes >= DiskHistory.minimumProgramBytes
        if !summary.topWriters.isEmpty || hasUnnamed {
            SectionTitle(title: "Top writers") { note("last 24 hours") }.padding(.top, 11)
            VStack(spacing: 0) {
                ForEach(Array(summary.topWriters.enumerated()), id: \.element.name) { index, writer in
                    if index > 0 { DottedRule() }
                    WriterRow(
                        name: writer.name, bytes: writer.dayBytes, share: writer.share,
                        detail: DiskText.lastHour(writer), isUnusual: summary.offenders.contains(writer))
                }
                if hasUnnamed {
                    if !summary.topWriters.isEmpty { DottedRule() }
                    WriterRow(
                        name: "Not named", bytes: summary.unnamedBytes,
                        share: Double(summary.unnamedBytes) / Double(max(summary.dayBytes, 1)),
                        detail: DiskText.unnamedDetail(summary))
                }
            }
            .padding(.top, 2)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Theme.text(12)).foregroundStyle(Theme.inkMuted)
    }

    private var chartLabel: String {
        guard let busiest = summary.busiestHour else { return "Nothing was written in the last 24 hours" }
        let over = summary.hours.count { $0.bytes >= DiskLimit.diskHour.bytes }
        let start = DiskText.time(busiest.start, calendar: calendar, style: clock)
        let alert =
            over == 0
            ? "" : ". \(over == 1 ? "1 hour is" : "\(over) hours are") over the \(DiskText.limit(.diskHour)) alert"
        return "Writes in each of the last 24 hours. The busiest, from \(start), took "
            + DiskText.size(busiest.bytes) + alert
    }
}

/// The head of the page while something is over a limit: a red triangle, what wrote, and how much.
private struct SpikeHead: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 10) {
            DialIcon.attention.view.foregroundStyle(Theme.failed)
            VStack(alignment: .leading, spacing: 0) {
                // Process names can be long; the whole name shows as a tip.
                Text(title).font(Theme.display(26, .semibold)).lineLimit(1).minimumScaleFactor(0.7).frame(height: 31)
                    .help(title)
                    .accessibilityAddTraits(.isHeader)
                Text(detail).font(Theme.mono(12, .semibold)).lineLimit(1).minimumScaleFactor(0.8).frame(height: 17)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Needs attention: \(title), \(detail)")
    }
}

/// Why a program probably wrote so much, and where that was found.
private struct CauseCard: View {
    let cause: (note: String, reason: String)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Likely cause").font(Theme.text(13, .medium))
                Spacer()
                Text(cause.note).font(Theme.text(12)).foregroundStyle(Theme.inkMuted)
            }
            .frame(height: 20)
            Text(cause.reason).font(Theme.text(13)).lineSpacing(4).frame(minHeight: 20)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.panel, in: .rect(cornerRadius: 4))
        .accessibilityElement(children: .combine)
    }
}

/// An amount over a window, with a bar of pixel blocks that is full at the window's limit.
private struct DiskMeter: View {
    let title: String
    let bytes: UInt64
    let limit: DiskLimit
    let isOver: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Theme.text(13)).frame(height: 20)
            Text(DiskText.size(bytes)).font(Theme.text(21, .medium)).frame(height: 27)
            Canvas { context, size in
                // Blocks 4 points wide and 2 apart, centred; a wider card gets more of them.
                let count = Int((size.width + 2) / 6)
                let left = ((size.width - (CGFloat(count) * 6 - 2)) / 2).rounded()
                let filled = DiskChart.filledBlocks(bytes, limit: limit, count: count)
                for index in 0..<count {
                    let block = CGRect(x: left + CGFloat(index) * 6, y: 0, width: 4, height: size.height)
                    let color = index >= filled ? Theme.line : isOver ? Theme.failed : Theme.ink
                    context.fill(Path(block), with: .color(color))
                }
            }
            .frame(height: 8)
            .padding(.vertical, 4)
            HStack(spacing: 4) {
                if isOver { DialIcon.failed.view }
                Text(DiskText.meterDetail(limit, isOver: isOver)).font(Theme.text(12))
            }
            .foregroundStyle(isOver ? Theme.failed : Theme.inkMuted)
            .frame(height: 17)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.panel, in: .rect(cornerRadius: 4))
        .accessibilityElement(children: .combine)
    }
}

/// The last 24 hours as bars, with the hourly limit once an hour has reached it, and the times below.
private struct HourChart: View {
    let chart: DiskChart

    /// Height of the tallest bar.
    private static let height: CGFloat = 64

    var body: some View {
        VStack(spacing: 0) {
            Canvas { context, size in draw(in: context, width: size.width) }
                .frame(height: Self.height + 5)
                .overlay {
                    if let limit = chart.limitHeight, let side = chart.labelSide {
                        GeometryReader { proxy in
                            Text("alert at \(DiskText.limit(.diskHour)) an hour")
                                .font(Theme.text(12))
                                .foregroundStyle(Theme.inkMuted)
                                .frame(height: 15)
                                // Just under the line, and clear of a last bar that crosses it.
                                .padding(
                                    .trailing,
                                    side == .trailing && chart.bars.last?.isOver == true
                                        ? pitch(proxy.size.width) : 0
                                )
                                .frame(maxWidth: .infinity, alignment: side == .trailing ? .trailing : .leading)
                                .offset(y: Self.height * (1 - limit) + 3)
                        }
                    }
                }
            Canvas { context, size in
                func label(_ text: String, x: CGFloat, anchor: UnitPoint) {
                    let label = Text(text).font(Theme.text(12)).foregroundStyle(Theme.inkMuted)
                    context.draw(label, at: CGPoint(x: x, y: size.height / 2), anchor: anchor)
                }
                for (index, tick) in chart.ticks.enumerated() {
                    // The first label starts at the chart's edge, the others are centred on their hour.
                    label(
                        tick.label, x: index == 0 ? 0 : tick.position * size.width,
                        anchor: index == 0 ? .leading : .center)
                }
                label("now", x: size.width, anchor: .trailing)
            }
            .frame(height: 16)
        }
    }

    /// The width of one bar's column.
    private func pitch(_ width: CGFloat) -> CGFloat { width / CGFloat(max(chart.bars.count, 1)) }

    private func draw(in context: GraphicsContext, width: CGFloat) {
        let pitch = pitch(width)
        let base = Self.height
        if let limit = chart.limitHeight {
            let y = base * (1 - limit)
            for span in chart.limitSpans {
                let ends = [span.lowerBound, span.upperBound].map { CGPoint(x: CGFloat($0) * pitch, y: y) }
                context.stroke(
                    Path { $0.addLines(ends) }, with: .color(Theme.inkMuted),
                    style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        for (index, bar) in chart.bars.enumerated() {
            let height = base * bar.height
            let rect = CGRect(
                x: (CGFloat(index) + 1 / 7) * pitch, y: base - height, width: pitch * 5 / 7, height: height)
            context.fill(Path(rect), with: .color(bar.isOver ? Theme.failed : Theme.ink))
        }
        var axis = Path(CGRect(x: 0, y: base, width: width, height: 1))
        for x in [0, width - 1] + chart.ticks.dropFirst().map({ $0.position * width }) {
            axis.addRect(CGRect(x: x.rounded(), y: base + 1, width: 1, height: 4))
        }
        context.fill(axis, with: .color(Theme.ink))
    }
}

/// One writer, set as a row of the schedule: the day's amount, its name and share, and the last hour's amount.
private struct WriterRow: View {
    let name: String
    let bytes: UInt64
    let share: Double?
    let detail: String
    /// Whether it is over its hourly limit.
    var isUnusual = false

    var body: some View {
        HStack(spacing: 8) {
            Text(DiskText.size(bytes)).font(Theme.text(13)).minimumScaleFactor(0.8)
                .frame(width: JobRow.timeWidth, alignment: .leading)
            VStack(spacing: 2) {
                HStack(spacing: 8) {
                    // As in the head, the whole name shows as a tip.
                    Text(name).font(Theme.text(13, .medium)).frame(maxWidth: .infinity, alignment: .leading)
                        .help(name)
                    if let share { Text(DiskText.percent(share)).font(Theme.text(13)).fixedSize() }
                }
                HStack(spacing: 8) {
                    Text(detail).foregroundStyle(Theme.inkMuted).frame(maxWidth: .infinity, alignment: .leading)
                    if isUnusual {
                        HStack(spacing: 4) {
                            DialIcon.failed.view
                            Text("unusual")
                        }
                        .foregroundStyle(Theme.failed)
                        .fixedSize()
                    }
                }
                .font(Theme.text(12))
            }
        }
        .lineLimit(1)
        .padding(6)
        .accessibilityElement(children: .combine)
    }
}
