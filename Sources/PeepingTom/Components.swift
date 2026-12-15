import PeepingTomCore
import SwiftUI

/// The design's flat square button: panel fill and ink border, ground on hover, and ink with a ground glyph while
/// pressed. No shadow and no movement.
struct IconButtonStyle: ButtonStyle {
    /// Fits the button to a label with words, instead of the square that holds one glyph.
    var isWide = false

    func makeBody(configuration: Configuration) -> some View {
        IconButtonFace(isPressed: configuration.isPressed, isWide: isWide) { configuration.label }
    }
}

/// The look of ``IconButtonStyle``.
struct IconButtonFace<Label: View>: View {
    var isPressed = false
    var isWide = false
    @ViewBuilder let label: Label
    // `@State` is a macro the Command Line Tools have no plugin for; the wrapper type works as a plain property.
    private let isHovered = State(initialValue: false)

    var body: some View {
        label
            .foregroundStyle(isPressed ? Theme.ground : Theme.ink)
            .padding(.horizontal, isWide ? 7 : 0)
            .frame(width: isWide ? nil : 22, height: 22)
            .background(isPressed ? Theme.ink : isHovered.wrappedValue ? Theme.ground : Theme.panel)
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.ink))
            .clipShape(.rect(cornerRadius: Theme.controlRadius))
            .contentShape(.rect)
            .onHover { isHovered.wrappedValue = $0 }
    }
}

/// A section's title in italic over an ink rule, with its count, or whatever else it is given, on the right.
struct SectionTitle<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Theme.display(18)).accessibilityAddTraits(.isHeader)
            Spacer()
            trailing
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 4)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink).frame(height: 1) }
    }
}

/// How many jobs a section holds, small and muted at the right of its title.
struct SectionCount: View {
    let count: Int

    var body: some View {
        Text("\(count)").font(Theme.mono(10)).foregroundStyle(Theme.inkMuted)
            .accessibilityLabel(count == 1 ? "1 job" : "\(count) jobs")
    }
}

/// The eye that hides a job or section from the list, or the open eye that puts it back: the glyph alone, with a
/// tip once the pointer rests on it.
struct ListEyeButton: View {
    /// Whether the button puts something back instead of hiding it.
    let putsBack: Bool
    let action: () -> Void

    var body: some View {
        let tip = putsBack ? "Put back in the list" : "Hide from the list"
        Button(action: action) {
            (putsBack ? DialIcon.putBack : DialIcon.hide).view.frame(width: 22, height: 22).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(tip)
        .accessibilityLabel(tip)
    }
}

/// Where a row leaves room for its hide or put back button, which the schedule lays over the row there, since
/// the row itself is one button.
struct RowButtonSlot: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// A one-point dotted rule in the line colour, between rows.
struct DottedRule: View {
    var color = Theme.line

    var body: some View {
        Line().stroke(color, style: StrokeStyle(lineWidth: 1, dash: [1, 1])).frame(height: 1)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.addLines([CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.maxX, y: rect.midY)]) }
        }
    }
}

/// A job's live state as shape, word and colour together: running, exit N, off or not loaded.
struct StateTag: View {
    let job: Job
    /// Drawn on the next job's solid fill, where the state colours don't read; the shape and word still tell it.
    var isOnFill = false

    var body: some View {
        if let state {
            HStack(spacing: 4) {
                shape(state.kind)
                Text(state.word)
            }
            .font(Theme.mono(10))
            .foregroundStyle(isOnFill ? Theme.accentInk : state.color)
            .fixedSize()
        }
    }

    private enum Kind { case running, failed, off, notLoaded }

    private var state: (kind: Kind, word: String, color: Color)? {
        if job.isDisabled { return (.off, "off", Theme.inkMuted) }
        if job.isLoaded == false { return (.notLoaded, "not loaded", Theme.inkMuted) }
        if job.status?.isRunning == true { return (.running, "running", Theme.running) }
        if job.lastRunFailed, let status = job.status?.lastExitStatus {
            return (.failed, "exit \(status)", Theme.failed)
        }
        return nil
    }

    private func shape(_ kind: Kind) -> some View {
        switch kind {
        case .running: DialIcon.running.view
        case .failed: DialIcon.failed.view
        case .off: DialIcon.off.view
        case .notLoaded: DialIcon.notLoaded.view
        }
    }
}

/// One job in a list: when, its name, a line of detail, and its live state.
///
/// The next job keeps its solid fill whatever happens. Under the pointer the name is underlined and an ordinary
/// row takes a light ink tint; picked with the arrow keys a small marker shows in the gutter and an ordinary row
/// takes a stronger tint. No outline, so a picked row never looks like the next job's.
struct JobRow: View {
    let job: Job
    let when: String
    let detail: String
    var isNext = false
    /// Under the pointer.
    var isPointed = false
    /// Picked with the arrow keys.
    var isFocused = false
    /// Leaves room for the eye the schedule lays over the row: left of the state tag for the one that hides, so
    /// the tag never moves when it appears.
    var hasButtonSlot = false
    /// A hidden job: its words are muted, and the room for its eye, which puts it back, is at the row's edge,
    /// where the eyes of the Hidden list line up.
    var isHidden = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            Text(when).font(Theme.mono(11)).frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                Text(job.displayName).font(Theme.display(14, italic: false))
                    .overlay(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
                        // An underline 3 pt below the baseline, clear of descenders, as in the design.
                        if isPointed { Rectangle().frame(height: 1).offset(y: 4) }
                    }
                Text(detail).font(Theme.mono(11)).foregroundStyle(isNext ? Theme.accentInk : Theme.inkMuted)
            }
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            if hasButtonSlot, !isHidden { buttonSlot }
            StateTag(job: job, isOnFill: isNext)
            if hasButtonSlot, isHidden { buttonSlot }
        }
        .foregroundStyle(isNext ? Theme.accentInk : isHidden ? Theme.inkMuted : Theme.ink)
        .padding(6)
        .background {
            RoundedRectangle(cornerRadius: Theme.controlRadius)
                .fill(isNext ? Theme.accent : Theme.ink.opacity(tint))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: tint)
        }
        .overlay(alignment: .leading) {
            if isFocused { FocusMarker().offset(x: -8) }
        }
        .contentShape(.rect)
    }

    private var buttonSlot: some View {
        // As wide as the eye's 22-point target, so a click on the tag beside it never lands on the eye.
        Color.clear.frame(width: 22, height: 16).anchorPreference(key: RowButtonSlot.self, value: .bounds) { $0 }
    }

    /// Ink over the ground for an ordinary row: 12% when picked with the keys, 6% under the pointer.
    private var tint: Double {
        if isNext { return 0 }
        return isFocused ? 0.12 : isPointed ? 0.06 : 0
    }

    /// A small ink triangle pointing at the row picked with the arrow keys.
    private struct FocusMarker: View {
        var body: some View {
            Path { path in
                path.addLines([CGPoint(x: 0, y: 0), CGPoint(x: 5, y: 5), CGPoint(x: 0, y: 10)])
                path.closeSubpath()
            }
            .fill(Theme.ink)
            .frame(width: 5, height: 10)
            .accessibilityHidden(true)
        }
    }
}

/// A row's source, the definition's own words, in ink with ground text.
struct SourceTip: View {
    let text: String

    var body: some View {
        // Without a fixed height, a source too long for the room it gets ends in an ellipsis.
        Text(text)
            .font(Theme.mono(12))
            .lineSpacing(1)
            .truncationMode(.tail)
            .foregroundStyle(Theme.ground)
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(Theme.ink, in: .rect(cornerRadius: Theme.controlRadius))
    }
}

/// The search box: magnifier, italic prompt and, once filled, a clear button and a heavier border.
struct SearchField: View {
    @Binding var text: String
    /// Set to ask for focus, on appearing or later; cleared once focused.
    @Binding var wantsFocus: Bool
    @FocusState private var isFocused: Bool

    var body: some View {
        let isFilled = !text.isEmpty
        HStack(spacing: 6) {
            DialIcon.search.view
            // A custom prompt, since a text field's own prompt ignores the font and colour given to it.
            TextField("Search jobs", text: $text)
                .labelsHidden()
                .textFieldStyle(.plain)
                .font(Theme.mono(14))
                .foregroundStyle(Theme.ink)
                .focused($isFocused)
                .overlay(alignment: .leading) {
                    if !isFilled {
                        Text("Search jobs").font(Theme.mono(14, italic: true)).foregroundStyle(Theme.inkMuted)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
            if isFilled {
                Button {
                    text = ""
                    isFocused = true
                } label: {
                    DialIcon.clear.view.frame(width: 16, height: 16).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .foregroundStyle(isFilled ? Theme.ink : Theme.inkMuted)
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(Theme.panel, in: .rect(cornerRadius: Theme.controlRadius))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.ink, lineWidth: isFilled ? 2 : 1)
        )
        .task(id: wantsFocus) {
            guard wantsFocus else { return }
            isFocused = true
            wantsFocus = false
        }
    }
}

/// The popover's footer: "read-only" on the left; on the right a time, or a spinner and "refreshing" while
/// jobs are read. Right after something is hidden it names that instead, with a way to undo.
struct PopoverFooter: View {
    let isLoading: Bool
    let trailing: String
    /// Shows the trailing text in full ink, to acknowledge a refresh the user asked for.
    var emphasizesTrailing = false
    /// What was just hidden, and how to take it back.
    var undo: (text: String, action: () -> Void)?

    var body: some View {
        HStack {
            Text(undo?.text ?? "read-only").lineLimit(1).truncationMode(.tail)
            Spacer()
            HStack(spacing: 6) {
                if let undo {
                    Button("Undo", action: undo.action)
                        .buttonStyle(.plain)
                        .font(Theme.mono(11, .semibold))
                        .foregroundStyle(Theme.ink)
                        .accessibilityHint("Puts it back in the list")
                } else if isLoading {
                    Spinner()
                    Text("refreshing")
                } else {
                    Text(trailing)
                        .foregroundStyle(emphasizesTrailing ? Theme.ink : Theme.inkMuted)
                        .fontWeight(emphasizesTrailing ? .semibold : .regular)
                }
            }
        }
        .font(Theme.mono(10))
        .foregroundStyle(Theme.inkMuted)
        .padding(.horizontal, 22)
        .padding(.vertical, 8)
        .overlay(alignment: .top) { Rectangle().fill(Theme.ink).frame(height: 1) }
    }

    /// The arc spinner, turning a quarter in each of four steps a second, still under reduced motion.
    private struct Spinner: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                let step = reduceMotion ? 0 : Int(context.date.timeIntervalSinceReferenceDate * 4) % 4
                DialIcon.spinner.view.rotationEffect(.degrees(Double(step) * 90))
            }
            .accessibilityLabel("Loading")
        }
    }
}

/// A notice in place of the schedule's list: an italic title, a muted line, and a way on if there is one.
struct Notice<Action: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                Text(title).font(Theme.display(21, .semibold)).accessibilityAddTraits(.isHeader)
                Text(detail).font(Theme.mono(11)).lineSpacing(3).foregroundStyle(Theme.inkMuted)
                    .frame(maxWidth: 255)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            action
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A text button with a dotted underline that turns solid under the pointer: "Refresh", "Clear search".
struct DottedLink: View {
    let title: String
    let action: () -> Void
    private let isHovered = State(initialValue: false)

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.mono(12, .medium))
                .overlay(alignment: .bottom) {
                    Group {
                        if isHovered.wrappedValue {
                            Rectangle().fill(Theme.ink).frame(height: 1)
                        } else {
                            DottedRule(color: Theme.ink)
                        }
                    }
                    .offset(y: 2)
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered.wrappedValue = $0 }
    }
}
