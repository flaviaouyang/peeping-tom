import PeepingTomCore
import SwiftUI

/// The page bar: a back button and the page's title over an ink rule, with room at the right for one action.
struct PageBar<Trailing: View>: View {
    let title: String
    let back: () -> Void
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            Button(action: back) { DialIcon.back.view }
                .buttonStyle(IconButtonStyle())
                .help("Back")
                .accessibilityLabel("Back")
            Text(title).font(Theme.display(22, .semibold)).accessibilityAddTraits(.isHeader)
            Spacer()
            trailing
        }
        // The design sets the title line 22 points tall, so the bar is 43 with its rule.
        .frame(height: 22)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .padding(.bottom, 1)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink).frame(height: 1) }
    }
}

extension PageBar where Trailing == EmptyView {
    /// A page bar with nothing at the right.
    ///
    /// - Parameters:
    ///   - title: The page's title.
    ///   - back: Goes back one page.
    init(title: String, back: @escaping () -> Void) {
        self.init(title: title, back: back) { EmptyView() }
    }
}

extension View {
    /// Keeps a page's content in a centred column at most 560 points wide, so a wide popover doesn't stretch its
    /// rows and tiles; the page bar above still spans the popover.
    func pageColumn() -> some View {
        frame(maxWidth: 560).frame(maxWidth: .infinity)
    }
}

extension View {
    /// Sets a row 33 points tall, its one-point rule included, as the design sets every row.
    ///
    /// - Parameter hasRule: Whether the rule is drawn; its room is kept without it.
    func settingsLine(hasRule: Bool = true) -> some View {
        frame(maxWidth: .infinity, minHeight: 32, maxHeight: 32, alignment: .leading).settingsRule(isDrawn: hasRule)
    }

    /// Adds the one-point rule above a row.
    ///
    /// - Parameter isDrawn: Whether the rule is drawn; its room is kept without it.
    func settingsRule(isDrawn: Bool = true) -> some View {
        padding(.top, 1)
            .overlay(alignment: .top) { if isDrawn { Rectangle().fill(Theme.line).frame(height: 1) } }
    }
}

/// Settings: who reads and what they hold, with a live preview; appearance; Apple's jobs; shortcuts; Refresh; Quit;
/// then opening at login (when the app runs installed) and the version with the check for updates, so that Quit
/// stays in view at the initial size; last, the switches of the optional parts and Keep awake.
struct SettingsView: View {
    @Bindable var model: AppModel
    var sceneMoment: SceneMoment?
    /// Opens scrolled to the end, for snapshots.
    let showsEnd: Bool
    /// Where the page is scrolled; set to bring Keep awake back after choosing an app.
    private let position = State(initialValue: ScrollPosition())
    /// Where the page was scrolled when the user left to choose an app, or 0. Held in state, since the page's first
    /// layout overwrites the model's.
    private let returnOffset: State<CGFloat>

    /// Creates the page.
    ///
    /// - Parameters:
    ///   - model: The app's model.
    ///   - sceneMoment: Holds the scene at one moment, for snapshots.
    ///   - showsEnd: Opens scrolled to the end, for snapshots.
    init(model: AppModel, sceneMoment: SceneMoment? = nil, showsEnd: Bool = false) {
        self.model = model
        self.sceneMoment = sceneMoment
        self.showsEnd = showsEnd
        returnOffset = State(initialValue: showsEnd ? 0 : model.settingsScrollOffset)
    }

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "Settings") { model.back() }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ReadingRoomView(
                        character: model.character, activity: model.activity,
                        moment: sceneMoment ?? (model.isOpen ? nil : SceneMoment())
                    )
                    // Centred in a wider popover, as on the schedule.
                    .frame(maxWidth: .infinity)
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
                    if let opensAtLogin = model.opensAtLogin {
                        line {
                            Toggle(
                                "Open at login",
                                isOn: Binding(get: { opensAtLogin }, set: { model.setOpensAtLogin($0) })
                            )
                            .toggleStyle(InkSwitchStyle())
                        }
                    }
                    lineButton("Check for updates") {
                        guard let updateInApp = model.updateInApp else {
                            NSWorkspace.shared.open(Self.releasesPage)
                            return
                        }
                        // The popover would otherwise cover the update's window.
                        model.closePopover()
                        updateInApp()
                    } trailing: {
                        if let version = Self.version { Text(version).foregroundStyle(Theme.inkMuted) }
                    }
                    .help(
                        model.updateInApp == nil
                            ? "Opens the releases page in your browser" : "Asks GitHub whether there is a new version")
                    PreferenceHeading(title: "Disk and Usage").padding(.top, 12).padding(.bottom, 6)
                    line {
                        Toggle("Disk", isOn: Binding(get: { model.disk.isOn }, set: { model.disk.setOn($0) }))
                            .toggleStyle(InkSwitchStyle())
                    }
                    if model.disk.isOn { diskLimits.padding(.leading, 16) }
                    usageSwitches
                    KeepAwakeSettings(model: model, monitor: model.keepAwake)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, ResizeGrip.side)
                .pageColumn()
            }
            .scrollIndicators(.never)
            .defaultScrollAnchor(showsEnd ? .bottom : nil)
            .scrollPosition(position.projectedValue)
            .onScrollGeometryChange(for: CGFloat.self) {
                $0.contentOffset.y
            } action: { _, offset in
                model.settingsScrollOffset = offset
            }
            .onAppear {
                guard returnOffset.wrappedValue > 0 else { return }
                position.wrappedValue.scrollTo(y: returnOffset.wrappedValue)
                // Once only: the page can appear again when the popover reopens.
                returnOffset.wrappedValue = 0
            }
        }
        .font(Theme.mono(14))
    }

    /// How much may be written before Disk says so; anything typed that isn't an amount puts the last one back.
    private var diskLimits: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Alerts when writes reach").font(Theme.mono(12)).foregroundStyle(Theme.inkMuted)
                .frame(height: 16).padding(.top, 7).padding(.bottom, 2)
            ForEach(DiskLimit.allCases, id: \.self) { limit in
                line {
                    HStack(spacing: 8) {
                        Text(DiskText.scope(limit)).accessibilityHidden(true)
                        Spacer()
                        EntryField(
                            title: DiskText.scope(limit), text: "\(model.disk.limits[limit])", model: model,
                            hint: "Whole gigabytes, 1 to 10000", width: 62
                        ) { typed in
                            if let amount = DiskLimits.gigabytes(typed) { model.disk.limits[limit] = amount }
                            return "\(model.disk.limits[limit])"
                        }
                        Text("GB").accessibilityHidden(true)
                    }
                }
            }
        }
    }

    /// Usage, what it does, and under it the vendors it asks and the menu bar's numbers. The vendors can be chosen
    /// while Usage is off, so none is asked unwanted once it is on; they are muted then, and the numbers can't be
    /// changed, since neither does anything yet.
    @ViewBuilder private var usageSwitches: some View {
        let usage = model.usage
        line {
            Toggle("Usage", isOn: Binding(get: { usage.isOn }, set: { usage.setOn($0) }))
                .toggleStyle(InkSwitchStyle())
        }
        // The design tucks the note up under the switch: 5 points into its row, 7 above the next.
        Text("Asks the vendors\u{2019} own tools, which go online.")
            .font(Theme.mono(12)).foregroundStyle(Theme.inkMuted)
            .lineLimit(1).minimumScaleFactor(0.9)
            .frame(height: 16)
            .padding(.top, -5).padding(.bottom, 7)
        VStack(spacing: 0) {
            ForEach(UsageVendor.allCases, id: \.self) { vendor in
                line {
                    Toggle(
                        isOn: Binding(get: { usage.vendors.contains(vendor) }, set: { usage.set(vendor, isOn: $0) })
                    ) {
                        HStack(spacing: 8) {
                            VendorLogo(vendor: vendor, size: 16).accessibilityHidden(true)
                                .opacity(usage.isOn ? 1 : 0.5)
                            Text(UsageText.name(vendor))
                        }
                    }
                    .toggleStyle(InkSwitchStyle(isMuted: !usage.isOn))
                }
            }
            line {
                Toggle(
                    "Numbers in the menu bar",
                    isOn: Binding(get: { usage.showsNumbers }, set: { usage.showsNumbers = $0 })
                )
                .toggleStyle(InkSwitchStyle(isMuted: !usage.isOn))
                // Dims it further.
                .disabled(!usage.isOn)
            }
        }
        .padding(.leading, 16)
    }

    /// Where new versions are published, for a copy of the app that can't update itself.
    private static let releasesPage = URL(string: "https://github.com/flaviaouyang/peeping-tom/releases/latest")!

    /// The app's version from its bundle, or nil when it runs unbundled, as `swift run` does.
    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    private func line<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content().settingsLine()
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
    /// Whether it has no effect for now, which draws it in the muted ink.
    var isMuted = false

    func makeBody(configuration: Configuration) -> some View {
        let ink = isMuted ? Theme.inkMuted : Theme.ink
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack {
                configuration.label
                Spacer()
                Capsule(style: .circular)
                    .fill(configuration.isOn ? ink : .clear)
                    .overlay(Capsule(style: .circular).strokeBorder(ink))
                    .frame(width: 32, height: 18)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? Theme.ground : ink).frame(width: 12, height: 12)
                            .padding(3)
                    }
            }
            .foregroundStyle(ink)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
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
                            title: action.title, combo: model.shortcuts.combo(for: action),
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
                .padding(.bottom, ResizeGrip.side)
                .pageColumn()
            }
            .scrollIndicators(.never)
        }
        .onDisappear { model.recordingAction = nil }
    }
}

/// The hint above the shortcuts: two lines 25 points tall with keys drawn as keycaps, in the failed colour when
/// keys were refused. Its height is fixed, so the rows below never move: where a long combination won't fit on a
/// line, the shorter wording is used.
struct ShortcutHintView: View {
    let hint: ShortcutHint

    var body: some View {
        ViewThatFits(in: .horizontal) {
            lines(hint.lines)
            lines(hint.compactLines)
        }
        .font(Theme.mono(12))
        .foregroundStyle(hint.isProblem ? Theme.failed : Theme.ink)
        .frame(maxWidth: .infinity, minHeight: 50, maxHeight: 50, alignment: .topLeading)
        .clipped()
        .padding(.top, 12)
        .padding(.bottom, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hint.spoken)
    }

    private func lines(_ lines: [[HintPiece]]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(spacing: 0) {
                    ForEach(Array(line.enumerated()), id: \.offset) { _, piece in
                        if case .text(let text) = piece { Text(text) } else { HintKeycap(keys: piece.display) }
                    }
                }
                .frame(height: 25)
                .fixedSize()
            }
        }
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
    let combo: KeyCombo
    let isRecording: Bool
    let toggle: () -> Void
    @FocusState private var isFocused: Bool
    private let isHovered = State(initialValue: false)
    /// Whether focus came with a key press. Focus from a click isn't drawn: only keyboard focus is, as
    /// `:focus-visible`.
    private let isFocusFromKeyboard = State(initialValue: false)

    var body: some View {
        let showsFocus = isFocused && isFocusFromKeyboard.wrappedValue
        Button(action: toggle) {
            Text(title).font(Theme.mono(13))
        }
        .buttonStyle(
            BindingStyle(
                keys: combo.display, isRecording: isRecording, isFocused: showsFocus,
                isHovered: isHovered.wrappedValue)
        )
        .focused($isFocused)
        .focusRing(showsFocus)
        .onHover { isHovered.wrappedValue = $0 }
        .onChange(of: isFocused) { _, focused in
            if focused { isFocusFromKeyboard.wrappedValue = NSApp.currentEvent?.type == .keyDown }
        }
        .accessibilityLabel(title)
        .accessibilityValue(isRecording ? "Recording" : combo.spoken)
        .accessibilityHint(isRecording ? "Press the new keys, or Escape to cancel" : "Records a new shortcut")
    }

    /// The row's look, which needs the pressed state.
    private struct BindingStyle: ButtonStyle {
        let keys: String
        let isRecording: Bool
        let isFocused: Bool
        let isHovered: Bool

        func makeBody(configuration: Configuration) -> some View {
            BindingRow(
                keys: keys, isRecording: isRecording, isFocused: isFocused, isHovered: isHovered,
                isPressed: configuration.isPressed
            ) {
                configuration.label
            }
        }
    }

    private struct BindingRow<Label: View>: View {
        let keys: String
        let isRecording: Bool
        let isFocused: Bool
        let isHovered: Bool
        let isPressed: Bool
        @ViewBuilder let label: Label
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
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
