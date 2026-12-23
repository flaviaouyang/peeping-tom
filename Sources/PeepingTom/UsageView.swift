import PeepingTomCore
import SwiftUI

/// The Usage page: how much of each vendor's limits is used, or a way to turn that on.
struct UsageView: View {
    let model: AppModel
    var sceneMoment: SceneMoment?
    /// Opens the lists of limit resets, for snapshots.
    var showsResets = false

    var body: some View {
        let usage = model.usage
        VStack(spacing: 0) {
            PopoverHeader(model: model)
            if !usage.isOn {
                PartOff(
                    model: model, sceneMoment: sceneMoment, title: "Usage is off",
                    detail: "When it\u{2019}s on, Peeping Tom shows how much of your Claude, Antigravity and ChatGPT "
                        + "limits is used, by asking the vendors\u{2019} own tools, which go online."
                ) {
                    Button("Turn on Usage") { usage.setOn(true) }.buttonStyle(OutlineButtonStyle())
                }
            } else {
                Rectangle().fill(Theme.line).frame(height: 1)
                if usage.vendors.isEmpty {
                    Notice(
                        title: "No vendor is on",
                        detail: "Turn on Claude, Antigravity or ChatGPT in Settings to see its limits."
                    ) {
                        DottedLink(title: "Open Settings") { model.perform(.settings) }
                    }
                } else {
                    cards
                }
            }
            PopoverFooter(
                isLoading: usage.isRefreshing, trailing: updated, emphasizesTrailing: usage.justRefreshed,
                refresh: model.footerRefresh,
                awake: model.awakeFooter)
        }
    }

    private var cards: some View {
        ScrollView {
            VStack(spacing: 11) {
                ForEach(UsageVendor.allCases.filter(model.usage.vendors.contains), id: \.self) { vendor in
                    VendorCard(
                        card: UsageCard(
                            vendor: vendor, usage: model.usage.usage[vendor], now: model.now,
                            calendar: model.calendar, clock: model.clock),
                        isOpen: showsResets)
                }
            }
            .padding(.top, 11)
            .padding(.horizontal, 12)
            .padding(.bottom, 20)
            .pageColumn()
        }
        .scrollIndicators(.never)
        .bottomFade()
    }

    /// "updated 08:52", or "tried 08:52" when no vendor answered; empty while Usage is off or nothing was asked yet.
    private var updated: String {
        guard model.usage.isOn, let date = model.usage.checkedAt else { return "" }
        let time = DiskText.time(date, calendar: model.calendar, style: model.clock)
        if !model.usage.hasReading { return "tried \(time)" }
        return "\(model.usage.justRefreshed ? "refreshed" : "updated") \(time)"
    }
}

/// One vendor: its logo and plan over a card with its limits, limit resets and tokens.
private struct VendorCard: View {
    let card: UsageCard
    /// Whether the list of limit resets is open.
    private let isOpen: State<Bool>

    init(card: UsageCard, isOpen: Bool) {
        self.card = card
        self.isOpen = State(initialValue: isOpen)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                VendorLogo(vendor: card.vendor)
                Spacer()
                if let label = card.label {
                    Text(label).font(Theme.text(12)).foregroundStyle(Theme.inkMuted).lineLimit(1)
                }
            }
            .frame(height: 20)
            .padding(.horizontal, 10)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                if let note = card.note { NoteLines(note: note) }
                ForEach(Array(card.lines.enumerated()), id: \.offset) { _, line in
                    switch line {
                    case .limit(let limit): LimitLine(limit: limit)
                    case .fact(let fact): FactLine(fact: fact)
                    }
                }
                if let resets = card.resets { ResetLines(resets: resets, isOpen: isOpen.projectedValue) }
                ForEach(card.tokens, id: \.name) { FactLine(fact: $0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.panel, in: .rect(cornerRadius: 4))
        }
    }
}

/// What is wrong with a vendor's reading, and what to do about it.
private struct NoteLines: View {
    let note: UsageCard.Note

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(note.what).font(Theme.text(13)).frame(minHeight: 20)
            if let todo = note.todo { MutedLine(text: todo) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// A muted line of advice under another.
private struct MutedLine: View {
    let text: String

    var body: some View {
        Text(text).font(Theme.text(12)).foregroundStyle(Theme.inkMuted).frame(minHeight: 17).padding(.bottom, 2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A limit: its name, a bar of pixel blocks with a mark where even use would be by now, the share used and the time
/// until it starts again.
private struct LimitLine: View {
    let limit: UsageCard.Limit

    var body: some View {
        HStack(spacing: 0) {
            Text(limit.name).font(Theme.text(13)).minimumScaleFactor(0.8).help(limit.name)
                .frame(width: 96, alignment: .leading)
            bar.padding(.leading, 8)
            Text(limit.used).font(Theme.text(13, limit.needsAttention ? .bold : .regular))
                .foregroundStyle(limit.needsAttention ? Theme.failed : Theme.ink)
                .frame(width: 44, alignment: .trailing)
            Text(limit.left ?? "").font(Theme.text(12)).foregroundStyle(Theme.inkMuted)
                .frame(width: 58, alignment: .trailing)
        }
        .lineLimit(1)
        .frame(height: 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(limit.name)
        .accessibilityValue(spoken)
    }

    private var bar: some View {
        Canvas { context, size in
            // Blocks 4 points wide and 2 apart, as on the Disk page; a wider card gets more of them.
            let count = Int((size.width + 2) / 6)
            let filled = UsageBar.filledBlocks(percent: limit.usedPercent, count: count)
            for index in 0..<count {
                let color = index >= filled ? Theme.line : limit.needsAttention ? Theme.failed : Theme.ink
                context.fill(Path(CGRect(x: index * 6, y: 6, width: 4, height: 8)), with: .color(color))
            }
            if let elapsed = limit.elapsed, let index = UsageBar.paceBlock(elapsed: elapsed, count: count) {
                context.fill(Path(CGRect(x: index * 6, y: 16, width: 4, height: 2)), with: .color(Theme.inkMuted))
            }
        }
        .frame(height: 20)
    }

    private var spoken: String {
        [
            "\(limit.needsAttention ? "Needs attention: " : "")\(limit.used) used",
            limit.elapsed.map { "\(Int($0 * 100))% of its time gone" }, limit.left.map { "starts again in \($0)" },
        ].compactMap { $0 }.joined(separator: ", ")
    }
}

/// A name on the left and a value on the right, with a muted word before it.
private struct FactLine: View {
    let fact: UsageCard.Fact

    var body: some View {
        HStack(spacing: 8) {
            Text(fact.name).font(Theme.text(13))
            Spacer(minLength: 0)
            if let detail = fact.detail { Text(detail).font(Theme.text(12)).foregroundStyle(Theme.inkMuted) }
            Text(fact.value).font(Theme.text(13))
        }
        .lineLimit(1)
        .frame(height: 20)
        .accessibilityElement(children: .combine)
    }
}

/// How many limit resets are left, which opens the list of them in place.
private struct ResetLines: View {
    let resets: UsageCard.Resets
    @Binding var isOpen: Bool

    var body: some View {
        if resets.canOpen {
            Button {
                isOpen.toggle()
            } label: {
                line
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityValue(isOpen ? "Open" : "Closed")
            if isOpen { list }
        } else {
            line.accessibilityElement(children: .combine)
        }
        if let hint = resets.hint { MutedLine(text: hint) }
    }

    private var line: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("Limit resets").font(Theme.text(13))
                if resets.canOpen {
                    DialIcon.chevron.view.rotationEffect(.degrees(isOpen ? 90 : 0)).scaleEffect(0.8)
                        .frame(width: 8, height: 8)
                }
            }
            Spacer(minLength: 0)
            if !isOpen, let detail = resets.detail {
                // Red here says why the tab is.
                Text(detail).font(Theme.text(12, resets.needsAttention ? .bold : .regular))
                    .foregroundStyle(resets.needsAttention ? Theme.failed : Theme.inkMuted)
            }
            Text(resets.value).font(Theme.text(13))
        }
        .lineLimit(1)
        .frame(height: 20)
        .contentShape(.rect)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(resets.items.enumerated()), id: \.offset) { _, item in
                DottedRule(color: Theme.inkMuted)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        Text(item.title).font(Theme.text(12)).lineLimit(1).help(item.title)
                        Spacer(minLength: 0)
                        if let expires = item.expires {
                            Text(expires).font(Theme.text(12, item.needsAttention ? .bold : .regular))
                                .foregroundStyle(item.needsAttention ? Theme.failed : Theme.ink)
                                .fixedSize()
                        }
                    }
                    .frame(height: 17)
                    if let refills = item.refills {
                        Text(refills).font(Theme.text(12)).foregroundStyle(Theme.inkMuted).frame(minHeight: 17)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 5)
                .accessibilityElement(children: .combine)
            }
            if let source = resets.source {
                DottedRule(color: Theme.inkMuted)
                MutedLine(text: source).padding(.top, 4)
            }
        }
        .padding(.top, 3)
    }
}
