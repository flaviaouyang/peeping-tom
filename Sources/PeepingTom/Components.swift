import PeepingTomCore
import SwiftUI

/// The design's square button: panel fill, ink border and a hard one-point shadow that disappears when pressed.
struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        IconButtonFace(isPressed: configuration.isPressed) { configuration.label }
    }
}

/// The look of ``IconButtonStyle``, also used for the label of a menu.
struct IconButtonFace<Label: View>: View {
    var isPressed = false
    @ViewBuilder let label: Label
    // `@State` is a macro the Command Line Tools have no plugin for; the wrapper type works as a plain property.
    private let isHovered = State(initialValue: false)

    var body: some View {
        label
            .foregroundStyle(Theme.ink)
            .frame(width: 22, height: 22)
            .background(isHovered.wrappedValue ? Theme.ground : Theme.panel)
            .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.ink))
            .clipShape(.rect(cornerRadius: Theme.controlRadius))
            .background(
                RoundedRectangle(cornerRadius: Theme.controlRadius).fill(Theme.ink).offset(x: 1, y: 1)
                    .opacity(isPressed ? 0 : 1)
            )
            .offset(x: isPressed ? 1 : 0, y: isPressed ? 1 : 0)
            .contentShape(.rect)
            .onHover { isHovered.wrappedValue = $0 }
    }
}

/// A section's title in italic with its count on the right, over an ink rule.
struct SectionTitle: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Theme.display(18)).accessibilityAddTraits(.isHeader)
            Spacer()
            Text("\(count)").font(Theme.mono(10)).foregroundStyle(Theme.inkMuted)
                .accessibilityLabel("\(count) jobs")
        }
        .padding(.horizontal, 2)
        .padding(.bottom, 4)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink).frame(height: 1) }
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
            .font(Theme.mono(10))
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

    @ViewBuilder
    private func shape(_ kind: Kind) -> some View {
        switch kind {
        case .running: Rectangle().frame(width: 6, height: 6)
        case .failed: Triangle().frame(width: 8, height: 7)
        case .off: Rectangle().strokeBorder(lineWidth: 1).frame(width: 6, height: 6)
        case .notLoaded:
            Rectangle().strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [2, 1])).frame(width: 7, height: 7)
        }
    }

    private struct Triangle: Shape {
        func path(in rect: CGRect) -> Path {
            Path {
                $0.addLines([
                    CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY),
                    CGPoint(x: rect.minX, y: rect.maxY),
                ])
                $0.closeSubpath()
            }
        }
    }
}

/// One job in a list: when, its name, why it runs, and its live state.
struct JobRow: View {
    let job: Job
    let when: String
    let why: String
    var isNext = false
    /// Picked with the arrow keys: a ring, so it never looks like the next job's filled row.
    var isHighlighted = false

    var body: some View {
        HStack(spacing: 8) {
            Text(when).font(Theme.mono(11)).frame(width: 52, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                Text(job.displayName).font(Theme.display(14, italic: false))
                Text(why).font(Theme.mono(11)).foregroundStyle(isNext ? Theme.accentInk : Theme.inkMuted)
            }
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            StateTag(job: job)
        }
        .foregroundStyle(isNext ? Theme.accentInk : Theme.ink)
        .padding(6)
        .background(
            isNext ? Theme.accent : isHighlighted ? Theme.panel : .clear, in: .rect(cornerRadius: Theme.controlRadius)
        )
        .overlay {
            if isHighlighted {
                RoundedRectangle(cornerRadius: Theme.controlRadius)
                    .strokeBorder(isNext ? Theme.accentInk : Theme.ink, lineWidth: 1.5)
                    .padding(isNext ? 2 : 0)
            }
        }
        .contentShape(.rect)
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
            PixelIcon.glass.view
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
                    PixelIcon.clear.view.frame(width: 16, height: 16).contentShape(.rect)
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

/// The popover's footer: "read-only" on the left, a spinner while loading and a time on the right.
struct PopoverFooter: View {
    let isLoading: Bool
    let trailing: String
    /// Shows the trailing text in full ink, to acknowledge a refresh the user asked for.
    var emphasizesTrailing = false

    var body: some View {
        HStack {
            Text("read-only")
            Spacer()
            if isLoading {
                Spinner()
            }
            Text(trailing)
                .foregroundStyle(emphasizesTrailing ? Theme.ink : Theme.inkMuted)
                .fontWeight(emphasizesTrailing ? .semibold : .regular)
        }
        .font(Theme.mono(10))
        .foregroundStyle(Theme.inkMuted)
        .padding(.horizontal, 22)
        .padding(.vertical, 8)
        .overlay(alignment: .top) { Rectangle().fill(Theme.ink).frame(height: 1) }
    }

    /// The pixel spinner, turning in four steps a second, still under reduced motion.
    private struct Spinner: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                let step = reduceMotion ? 0 : Int(context.date.timeIntervalSinceReferenceDate * 4) % 4
                PixelIcon.spinner.view.rotationEffect(.degrees(Double(step) * 90))
            }
            .accessibilityLabel("Loading")
        }
    }
}
