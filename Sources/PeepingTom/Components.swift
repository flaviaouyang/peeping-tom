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

/// How many jobs, or other things, a section holds, small and muted at the right of its title.
struct SectionCount: View {
    let count: Int
    /// What VoiceOver calls one of them.
    var noun = "job"

    var body: some View {
        Text("\(count)").font(Theme.text(12)).foregroundStyle(Theme.inkMuted)
            .accessibilityLabel(count == 1 ? "1 \(noun)" : "\(count) \(noun)s")
    }
}

/// The eye that hides a job or section from the list, or the open eye that puts it back: the glyph alone, with a
/// tip once the pointer rests on it.
///
/// The one that hides is small and muted, with its right edge in line with the text around it, until the pointer is
/// on it.
struct ListEyeButton: View {
    /// Whether the button puts something back instead of hiding it.
    let putsBack: Bool
    let action: () -> Void
    private let isHovered = State(initialValue: false)

    init(putsBack: Bool, action: @escaping () -> Void) {
        self.putsBack = putsBack
        self.action = action
    }

    var body: some View {
        let tip = putsBack ? "Put back in the list" : "Hide from the list"
        Button(action: action) {
            (putsBack ? DialIcon.putBack : DialIcon.hide).view
                .scaleEffect(putsBack ? 1 : 0.8, anchor: .trailing)
                .foregroundStyle(putsBack || isHovered.wrappedValue ? Theme.ink : Theme.inkMuted)
                .frame(width: 22, height: 22, alignment: putsBack ? .center : .trailing)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered.wrappedValue = $0 }
        .help(tip)
        .accessibilityLabel(tip)
    }
}

extension View {
    /// Reports when the pointer has rested on something for a moment, so moving across a list doesn't flash a
    /// button on everything it crosses.
    ///
    /// - Parameters:
    ///   - isPointed: Whether the pointer is on it.
    ///   - isRested: Set once the pointer has stayed 0.3 seconds, and cleared when it leaves.
    func onRest(isPointed: Bool, isRested: Binding<Bool>) -> some View {
        task(id: isPointed) {
            isRested.wrappedValue = false
            guard isPointed, (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
            isRested.wrappedValue = true
        }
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

extension View {
    /// Fades a scrolled page out over its last 8 points, as on the schedule.
    func bottomFade() -> some View {
        mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 8)
            }
        }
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

    var body: some View {
        if let state {
            HStack(spacing: 4) {
                shape(state.kind)
                Text(state.word)
            }
            .font(Theme.text(12))
            .foregroundStyle(state.color)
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

/// One job in a list: when, its name with how soon it runs at the right, then a line of detail with its live state
/// at the right, so each kind of fact can be read straight down the list.
///
/// Under the pointer the name is underlined and the row takes a light ink tint; picked with the arrow keys a small
/// marker shows in the gutter and the row takes a stronger tint.
struct JobRow: View {
    let job: Job
    let when: String
    /// How soon it runs, such as "in 8 min"; `nil` for a job without a next run.
    let due: String?
    /// The line under the name; `nil` leaves it blank, so every row is as tall.
    let detail: String?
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
    /// Width of the time column: room for "12:30PM".
    static let timeWidth: CGFloat = 58
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 8) {
            Text(when).font(Theme.text(13)).frame(width: Self.timeWidth, alignment: .leading)
            VStack(spacing: 2) {
                HStack(spacing: 8) {
                    Text(job.displayName).font(Theme.text(13, .medium))
                        .overlay(alignment: Alignment(horizontal: .leading, vertical: .firstTextBaseline)) {
                            // An underline 3 pt below the baseline, clear of descenders, as in the design.
                            if isPointed { Rectangle().frame(height: 1).offset(y: 4) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let due { Text(due).font(Theme.text(13)).fixedSize() }
                }
                HStack(spacing: 8) {
                    Text(detail ?? " ").font(Theme.text(12)).foregroundStyle(Theme.inkMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if hasButtonSlot, !isHidden { buttonSlot }
                    StateTag(job: job)
                }
            }
            .lineLimit(1)
            .truncationMode(.tail)
            if hasButtonSlot, isHidden { buttonSlot }
        }
        .foregroundStyle(isHidden ? Theme.inkMuted : Theme.ink)
        .padding(6)
        .background {
            RoundedRectangle(cornerRadius: Theme.controlRadius)
                .fill(Theme.ink.opacity(tint))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: tint)
        }
        .overlay(alignment: .leading) {
            if isFocused { FocusMarker().offset(x: -8) }
        }
        .contentShape(.rect)
    }

    private var buttonSlot: some View {
        // As wide as the eye's 22-point target, so a click on the tag beside it never lands on the eye, and no
        // taller than the line it sits in, so the row keeps its height when the eye appears.
        Color.clear.frame(width: 22, height: 14).anchorPreference(key: RowButtonSlot.self, value: .bounds) { $0 }
    }

    /// Ink over the ground: 12% when picked with the keys, 6% under the pointer.
    private var tint: Double {
        isFocused ? 0.12 : isPointed ? 0.06 : 0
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

/// The search box: magnifier, italic prompt and, once filled, a clear button and a heavier border.
struct SearchField: View {
    /// What to search, shown while the box is empty.
    var prompt = "Search jobs"
    @Binding var text: String
    /// Set to ask for focus, on appearing or later; cleared once focused.
    @Binding var wantsFocus: Bool
    @FocusState private var isFocused: Bool

    var body: some View {
        let isFilled = !text.isEmpty
        HStack(spacing: 6) {
            DialIcon.search.view
            // A custom prompt, since a text field's own prompt ignores the font and colour given to it.
            TextField(prompt, text: $text)
                .labelsHidden()
                .textFieldStyle(.plain)
                .font(Theme.mono(14))
                .foregroundStyle(Theme.ink)
                .focused($isFocused)
                .overlay(alignment: .leading) {
                    if !isFilled {
                        Text(prompt).font(Theme.mono(14, italic: true)).foregroundStyle(Theme.inkMuted)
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

/// The popover's footer: on the left the promise never to touch the user's jobs or, while the Mac is kept awake, why
/// and a way to stop; on the right a time and the Refresh shortcut, which a click runs too, or a spinner and "refreshing" while jobs are read. Right after something
/// is hidden it names that instead, with a way to undo.
struct PopoverFooter: View {
    let isLoading: Bool
    let trailing: String
    /// Shows the trailing text in full ink, to acknowledge a refresh the user asked for.
    var emphasizesTrailing = false
    /// The Refresh shortcut, shown after the time, and what a click on the two does.
    var refresh: (keys: String, action: () -> Void)?
    /// What was just hidden, and how to take it back.
    var undo: (text: String, action: () -> Void)?
    /// Why the Mac is being kept awake, and how to stop.
    var awake: (reason: String, turnOff: () -> Void)?

    var body: some View {
        HStack(spacing: 0) {
            if undo == nil, let awake {
                HStack(spacing: 8) {
                    // Cut in the middle, so "+1" stays in view after a long name.
                    Text(awake.reason).font(Theme.mono(10, .medium)).lineLimit(1).truncationMode(.middle)
                        .help(awake.reason)
                    Button(action: awake.turnOff) {
                        Text("turn off")
                            .overlay(alignment: .bottom) { Rectangle().frame(height: 1).offset(y: 1) }
                            .fixedSize()
                            // Easier to hit than the word alone, without making the footer taller.
                            .padding(6).contentShape(.rect).padding(-6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Turn off Keep awake")
                }
                .foregroundStyle(Theme.ink)
            } else {
                Text(undo?.text ?? "never touches your jobs").lineLimit(1).truncationMode(.tail)
            }
            // Wider than the gap inside the awake group, so "turn off" reads with the reason it ends.
            Spacer(minLength: 12)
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
                } else if let refresh, !emphasizesTrailing, !trailing.isEmpty {
                    Button(action: refresh.action) {
                        HStack(spacing: 6) {
                            Text(trailing)
                            Text(refresh.keys).font(.system(size: 10)).foregroundStyle(Theme.ink)
                        }
                        // Easier to hit, without making the footer taller.
                        .padding(6).contentShape(.rect).padding(-6)
                    }
                    .buttonStyle(.plain)
                    .help("Refresh (\(refresh.keys))")
                    .accessibilityLabel("\(trailing). Refresh")
                } else {
                    Text(trailing)
                        .foregroundStyle(emphasizesTrailing ? Theme.ink : Theme.inkMuted)
                        .fontWeight(emphasizesTrailing ? .semibold : .regular)
                }
            }
            .fixedSize()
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
