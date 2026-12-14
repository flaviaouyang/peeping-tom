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
                        model.screen = .appearance
                    } trailing: {
                        HStack(spacing: 8) {
                            Text(model.appearance.mode.title).foregroundStyle(Theme.inkMuted)
                            DialIcon.chevron.view
                        }
                    }
                    .accessibilityValue(model.appearance.mode.title)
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

/// The app-local shortcuts: click one to record a new combination; conflicts are refused with a reason.
struct ShortcutsView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "Keyboard shortcuts") { model.back() }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(hint)
                        .font(Theme.mono(12))
                        .lineSpacing(2)
                        .frame(minHeight: 34, alignment: .topLeading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                        .padding(.bottom, 7)
                        .accessibilityAddTraits(.updatesFrequently)
                    ForEach([ShortcutAction.search, .refresh, .previous, .next, .open], id: \.self, content: binding)
                    Color.clear.frame(height: 12)
                    ForEach([ShortcutAction.settings, .back, .quit], id: \.self, content: binding)
                    Button("Restore defaults") { model.restoreDefaultShortcuts() }
                        .buttonStyle(.plain)
                        .font(Theme.mono(12))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.ink))
                        .padding(.top, 20)
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.never)
        }
        .onDisappear { model.recordingAction = nil }
    }

    private var hint: String {
        guard let action = model.recordingAction else {
            return "Select an action to change its shortcut. Shortcuts work while Peeping Tom is active."
        }
        return model.shortcutProblem ?? "Press a new shortcut for \(action.title). Click again to cancel."
    }

    private func binding(_ action: ShortcutAction) -> some View {
        ShortcutBinding(
            title: action.title, keys: model.shortcuts.combo(for: action).display,
            isRecording: model.recordingAction == action
        ) {
            model.recordingAction = model.recordingAction == action ? nil : action
        }
    }
}

/// One action and its keys; the keys turn ink on hover and while recording.
struct ShortcutBinding: View {
    let title: String
    let keys: String
    let isRecording: Bool
    let toggle: () -> Void
    private let isHovered = State(initialValue: false)

    var body: some View {
        let isInk = isRecording || isHovered.wrappedValue
        Button(action: toggle) {
            HStack {
                Text(title).font(Theme.mono(13))
                Spacer()
                Text(isRecording ? "Press keys\u{2026}" : keys)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isInk ? Theme.ground : Theme.ink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(minWidth: 50)
                    .background(isInk ? Theme.ink : Theme.panel, in: .rect(cornerRadius: Theme.controlRadius))
                    .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.line))
            }
            .frame(height: 40)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered.wrappedValue = $0 }
        .accessibilityLabel("\(title), \(keys)")
        .accessibilityHint(isRecording ? "Press the new keys, or activate again to cancel" : "Records a new shortcut")
    }
}
