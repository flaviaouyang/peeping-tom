import PeepingTomCore
import SwiftUI

/// The page bar: a back button and the page's title over an ink rule.
struct PageBar: View {
    let title: String
    let back: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: back) { DialIcon.back.view }
                .buttonStyle(IconButtonStyle())
                .help("Back")
                .accessibilityLabel("Back")
            Text(title).font(Theme.display(22, .semibold)).accessibilityAddTraits(.isHeader)
            Spacer()
        }
        // The design sets the title line 22 points tall, so the bar is 43 with its rule.
        .frame(height: 22)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .padding(.bottom, 1)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink).frame(height: 1) }
    }
}

/// Settings: who reads and what they hold, with a live preview; appearance; Apple's jobs; shortcuts; Refresh and
/// Quit.
struct SettingsView: View {
    @Bindable var model: AppModel
    var sceneMoment: SceneMoment?

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "Settings") { model.back() }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ReadingRoomView(
                        character: model.character, activity: model.activity,
                        moment: sceneMoment ?? (model.isOpen ? nil : SceneMoment())
                    )
                    .padding(.vertical, 6)
                    // The design's margins collapse: 9 above this heading after the scene's 6.
                    PreferenceHeading(title: "Character").padding(.top, 3).padding(.bottom, 6)
                    HStack(spacing: 5) {
                        ForEach(SceneCharacter.allCases) { character in
                            PickerTile(title: character.title, isChosen: model.character == character) {
                                model.character = character
                            } art: {
                                MiniArt(layer: PaintedScene.shared?.characters[character]?.idle, kind: .character)
                            }
                        }
                    }
                    .padding(.bottom, 10)
                    PreferenceHeading(title: "Activity").padding(.bottom, 6)
                    HStack(spacing: 5) {
                        ForEach(SceneActivity.allCases) { activity in
                            PickerTile(title: activity.title, isChosen: model.activity == activity) {
                                model.activity = activity
                            } art: {
                                MiniArt(layer: PaintedScene.shared?.activities[activity]?.idle, kind: .activity)
                            }
                        }
                    }
                    .padding(.bottom, 14)
                    lineButton("Appearance") {
                        model.appearanceFocus = nil
                        model.appearanceScrollOffset = 0
                        model.screen = .appearance
                    } trailing: {
                        HStack(spacing: 8) {
                            Text(model.appearance.mode.title).foregroundStyle(Theme.inkMuted)
                            DialIcon.chevron.view
                        }
                    }
                    line {
                        Toggle("Show Apple\u{2019}s jobs (\(model.appleJobCount))", isOn: $model.showsAppleJobs)
                            .toggleStyle(InkSwitchStyle())
                    }
                    lineButton("Keyboard shortcuts") {
                        model.screen = .shortcuts
                    } trailing: {
                        DialIcon.chevron.view
                    }
                    lineButton("Refresh") {
                        model.perform(.refresh)
                    } trailing: {
                        keys(refreshTrailing, systemFont: !model.isLoading && !model.justRefreshed)
                    }
                    lineButton("Quit Peeping Tom") {
                        model.perform(.quit)
                    } trailing: {
                        keys(model.shortcuts.combo(for: .quit).display)
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.never)
        }
        .font(Theme.mono(14))
    }

    /// A row 33 points tall, its one-point rule included, as the design sets every row.
    private func line<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(maxWidth: .infinity, minHeight: 32, maxHeight: 32, alignment: .leading)
            .padding(.top, 1)
            .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    /// The Refresh row's shortcut, or what a refresh is doing, so the row answers a click.
    private var refreshTrailing: String {
        if model.isLoading { return "refreshing\u{2026}" }
        if model.justRefreshed { return "refreshed" }
        return model.shortcuts.combo(for: .refresh).display
    }

    /// Keys in the system font, as the design sets them, or a word about a refresh in the body font.
    private func keys(_ text: String, systemFont: Bool = true) -> some View {
        Text(text).font(systemFont ? .system(size: 12) : Theme.mono(14)).tracking(systemFont ? 1 : 0)
    }

    private func lineButton<Trailing: View>(
        _ title: String, action: @escaping () -> Void, @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        Button(action: action) {
            line {
                HStack {
                    Text(title)
                    Spacer()
                    trailing()
                }
                .contentShape(.rect)
            }
        }
        .buttonStyle(.plain)
    }
}

/// A preference's title in Cormorant, set 20 points tall as the design sets it (Cormorant's own line is taller).
struct PreferenceHeading: View {
    let title: String

    var body: some View {
        Text(title).font(Theme.display(20, .semibold)).frame(height: 20).accessibilityAddTraits(.isHeader)
    }
}

/// A choice tile: a small drawing over its name, outlined in ink when chosen.
struct PickerTile<Art: View>: View {
    let title: String
    let isChosen: Bool
    let choose: () -> Void
    @ViewBuilder let art: Art

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 0) {
                art
                Text(title).font(Theme.mono(10)).lineLimit(1)
            }
            // The design's 3 and 5 points inside a one-point border that adds to the tile's height.
            .padding(.top, 4)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity)
            .background(isChosen ? Theme.panel : .clear, in: .rect(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4).strokeBorder(
                    isChosen ? Theme.ink : Theme.line, lineWidth: isChosen ? 2 : 1)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A character or activity drawn small for its tile, cropped as the design crops it.
struct MiniArt: View {
    enum Kind { case character, activity }

    let layer: PaintedLayer?
    let kind: Kind

    /// The figure box's corner in the scene; both kinds are drawn relative to it.
    private static let boxOrigin = CGPoint(x: 104, y: 12)

    var body: some View {
        let (size, offset, scale): (CGSize, CGPoint, CGFloat) =
            switch kind {
            case .character: (CGSize(width: 56, height: 42), CGPoint(x: 6, y: 0), 0.5)
            case .activity: (CGSize(width: 56, height: 32), CGPoint(x: -8, y: -20), 60.0 / 88)
            }
        Canvas { context, _ in
            context.translateBy(x: offset.x, y: offset.y)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -Self.boxOrigin.x, y: -Self.boxOrigin.y)
            layer?.draw(in: context)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .accessibilityHidden(true)
    }
}

/// The design's switch: an ink-outlined pill whose knob turns paper on ink when on.
struct InkSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack {
                configuration.label
                Spacer()
                Capsule(style: .circular)
                    .fill(configuration.isOn ? Theme.ink : .clear)
                    .overlay(Capsule(style: .circular).strokeBorder(Theme.ink))
                    .frame(width: 32, height: 18)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? Theme.ground : Theme.ink).frame(width: 12, height: 12)
                            .padding(3)
                    }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Show Apple's jobs"))
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// The app-local shortcuts: click one to record a new combination; refused keys are explained above the list,
/// which keeps its place whatever the hint says.
struct ShortcutsView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "Keyboard shortcuts") { model.back() }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ShortcutHintView(hint: model.shortcutHint)
                    ForEach(ShortcutAction.allCases, id: \.self) { action in
                        ShortcutBinding(
                            title: action.title, keys: model.shortcuts.combo(for: action).display,
                            isRecording: model.recordingAction == action
                        ) {
                            model.recordingAction = model.recordingAction == action ? nil : action
                        }
                    }
                    Button("Restore defaults") { model.restoreDefaultShortcuts() }
                        .buttonStyle(OutlineButtonStyle())
                        .padding(.top, 18)
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.never)
        }
        .onDisappear { model.recordingAction = nil }
    }
}

/// The hint above the shortcuts: lines 25 points tall with keys drawn as keycaps, in the failed colour when keys
/// were refused. It keeps room for two lines, so the rows below don't move as it changes.
struct ShortcutHintView: View {
    let hint: ShortcutHint

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(hint.lines.enumerated()), id: \.offset) { _, line in
                WrappingLine(lineHeight: 25, spaceWidth: Self.spaceWidth) {
                    ForEach(Array(Self.tokens(line).enumerated()), id: \.offset) { _, token in
                        Group {
                            if token.isKey { HintKeycap(keys: token.text) } else { Text(token.text) }
                        }
                        .layoutValue(key: SpaceBefore.self, value: token.spaceBefore)
                    }
                }
            }
        }
        .font(Theme.mono(12))
        .foregroundStyle(hint.isProblem ? Theme.failed : Theme.ink)
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hint.spoken)
        .onChange(of: hint) { _, new in
            guard new != .intro else { return }
            AccessibilityNotification.Announcement(new.spoken).post()
        }
    }

    /// A space in IBM Plex Mono at 12 points: its advance is 600 units of 1,000 to the em.
    private static let spaceWidth: CGFloat = 7.2

    /// A word or keycap, and whether a space comes before it.
    private struct Token {
        let text: String
        let isKey: Bool
        let spaceBefore: Bool
    }

    /// Splits a line into words and keycaps, so a line too long for a narrow popover wraps between words.
    private static func tokens(_ line: [HintPiece]) -> [Token] {
        var tokens: [Token] = []
        var pendingSpace = false
        for piece in line {
            switch piece {
            case .key(let keys):
                tokens.append(Token(text: keys, isKey: true, spaceBefore: pendingSpace))
                pendingSpace = false
            case .text(let text):
                for (index, word) in text.split(separator: " ", omittingEmptySubsequences: false).enumerated() {
                    if index > 0 { pendingSpace = true }
                    guard !word.isEmpty else { continue }
                    tokens.append(Token(text: String(word), isKey: false, spaceBefore: pendingSpace))
                    pendingSpace = false
                }
            }
        }
        return tokens
    }
}

/// Whether a space separates a ``WrappingLine`` item from the one before it on the same row.
private struct SpaceBefore: LayoutValueKey {
    static let defaultValue = false
}

/// Lays words and keycaps left to right in rows of a fixed height, centred in each row, wrapping between them
/// when the next would overflow.
private struct WrappingLine: Layout {
    let lineHeight: CGFloat
    let spaceWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let places = arrange(subviews, width: proposal.width ?? .infinity)
        let rows = (places.map(\.row).max() ?? -1) + 1
        let widest = zip(places, subviews).map { $0.x + $1.sizeThatFits(.unspecified).width }.max() ?? 0
        return CGSize(width: proposal.width ?? widest, height: CGFloat(max(rows, 1)) * lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (place, subview) in zip(arrange(subviews, width: bounds.width), subviews) {
            subview.place(
                at: CGPoint(x: bounds.minX + place.x, y: bounds.minY + (CGFloat(place.row) + 0.5) * lineHeight),
                anchor: .leading, proposal: .unspecified)
        }
    }

    /// Each item's row and its offset in that row.
    private func arrange(_ subviews: Subviews, width: CGFloat) -> [(row: Int, x: CGFloat)] {
        var places: [(row: Int, x: CGFloat)] = []
        var (row, x) = (0, CGFloat(0))
        for subview in subviews {
            let itemWidth = subview.sizeThatFits(.unspecified).width
            let gap = subview[SpaceBefore.self] && x > 0 ? spaceWidth : 0
            if x > 0, x + gap + itemWidth > width {
                (row, x) = (row + 1, 0)
                places.append((row, 0))
            } else {
                places.append((row, x + gap))
                x += gap
            }
            x += itemWidth
        }
        return places
    }
}

/// A key or combination inside the hint's text, as a small keycap.
private struct HintKeycap: View {
    let keys: String

    var body: some View {
        Text(keys)
            .font(.system(size: 12, weight: .medium))
            .tracking(0.48)
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            // The design's 5 points of padding inside a one-point border.
            .padding(.horizontal, 6)
            .frame(minWidth: 25, minHeight: 20, maxHeight: 20)
            .background(Theme.panel, in: .rect(cornerRadius: 3))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.line))
    }
}

/// One action and its keys in a row 42 points tall. The keycap outlines in ink on hover and fills with ink while
/// recording, pressed or focused.
struct ShortcutBinding: View {
    let title: String
    let keys: String
    let isRecording: Bool
    let toggle: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: toggle) {
            Text(title).font(Theme.mono(13))
        }
        .buttonStyle(BindingStyle(keys: keys, isRecording: isRecording, isFocused: isFocused))
        .focused($isFocused)
        .focusRing(isFocused)
        .accessibilityLabel(title)
        .accessibilityValue(isRecording ? "Recording" : keys)
        .accessibilityHint(isRecording ? "Press the new keys, or Escape to cancel" : "Records a new shortcut")
    }

    /// The row's look, which needs the pressed state.
    private struct BindingStyle: ButtonStyle {
        let keys: String
        let isRecording: Bool
        let isFocused: Bool

        func makeBody(configuration: Configuration) -> some View {
            BindingRow(
                keys: keys, isRecording: isRecording, isFocused: isFocused, isPressed: configuration.isPressed
            ) {
                configuration.label
            }
        }
    }

    private struct BindingRow<Label: View>: View {
        let keys: String
        let isRecording: Bool
        let isFocused: Bool
        let isPressed: Bool
        @ViewBuilder let label: Label
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        private let isHovered = State(initialValue: false)

        var body: some View {
            let isHovered = isHovered.wrappedValue
            let isFilled = isRecording || isPressed || isFocused
            let fade: Animation? = reduceMotion ? nil : .easeOut(duration: 0.09)
            HStack {
                label
                Spacer()
                Text(isRecording ? "Press keys\u{2026}" : keys)
                    .font(isRecording ? Theme.mono(12, .medium) : .system(size: 13, weight: .medium))
                    .tracking(isRecording ? 0 : 0.52)
                    .lineLimit(1)
                    // The design's 6 points of padding inside a one-point border.
                    .padding(.horizontal, 7)
                    .frame(minWidth: 66, minHeight: 25, maxHeight: 25)
                    .animation(fade) { keycap in
                        keycap
                            .foregroundStyle(isFilled ? Theme.ground : Theme.ink)
                            .background(
                                isFilled ? Theme.ink : isHovered ? Theme.ground : Theme.panel,
                                in: .rect(cornerRadius: 3)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 3).strokeBorder(isHovered ? Theme.ink : Theme.line))
                    }
            }
            .frame(height: 41)
            .padding(.bottom, 1)
            .animation(fade) { $0.background(isHovered ? Theme.panel : .clear) }
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
            .contentShape(.rect)
            .onHover { self.isHovered.wrappedValue = $0 }
        }
    }
}

/// The design's outlined text button: an ink border, panel on hover and ink with ground text while pressed.
struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        OutlineButtonFace(isPressed: configuration.isPressed) { configuration.label }
    }

    private struct OutlineButtonFace<Label: View>: View {
        let isPressed: Bool
        @ViewBuilder let label: Label
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        private let isHovered = State(initialValue: false)

        var body: some View {
            label
                .font(Theme.mono(12))
                // The design's 6 by 10 points of padding inside a one-point border.
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.09)) { face in
                    face
                        .foregroundStyle(isPressed ? Theme.ground : Theme.ink)
                        .background(
                            isPressed ? Theme.ink : isHovered.wrappedValue ? Theme.panel : .clear,
                            in: .rect(cornerRadius: Theme.controlRadius))
                }
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.ink))
                .contentShape(.rect)
                .onHover { isHovered.wrappedValue = $0 }
        }
    }
}
