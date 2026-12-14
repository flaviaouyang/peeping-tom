import PeepingTomCore
import SwiftUI

/// A control on the Appearance page that can hold keyboard focus.
enum AppearanceControl: Hashable {
    case mode(AppearanceMode)
    case palette(PaletteID)
}

/// Appearance: System, Light or Dark, and the palette for each appearance, applied as soon as it is chosen.
struct AppearanceView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var focus: AppearanceControl?
    /// Where the page is scrolled; starts at the model's saved offset, which survives the redraw a new palette
    /// causes.
    private let position: State<ScrollPosition>

    /// Creates the page, scrolled to where it was before a redraw.
    ///
    /// - Parameter model: The app's model.
    init(model: AppModel) {
        self.model = model
        position = State(initialValue: ScrollPosition(y: model.appearanceScrollOffset))
    }

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "Appearance") { model.back() }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    modes
                    Text(note)
                        .font(Theme.mono(11))
                        .foregroundStyle(Theme.inkMuted)
                        .frame(height: 16)
                        .padding(.top, 8)
                    palettes("Light palette", isNight: false, choice: $model.appearance.palettes.light)
                    palettes("Dark palette", isNight: true, choice: $model.appearance.palettes.dark)
                }
                .padding(.top, 18)
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
                .pageColumn()
            }
            .scrollIndicators(.never)
            .scrollPosition(position.projectedValue)
            .onScrollGeometryChange(for: CGFloat.self) {
                $0.contentOffset.y
            } action: { _, offset in
                model.appearanceScrollOffset = offset
            }
        }
        // A new palette redraws the whole popover with fresh state, so keyboard focus is put back where it was;
        // a click with no keyboard focus restores none.
        .onAppear { focus = model.appearanceFocus }
        .onChange(of: focus) { _, control in
            if let control { model.appearanceFocus = control }
        }
    }

    /// In System mode the colour scheme is the macOS appearance, so it can say which one that is.
    private var note: String {
        guard model.appearance.mode == .system else { return "Overrides the macOS appearance." }
        return "macOS is using \(colorScheme == .dark ? "dark" : "light") mode."
    }

    private var modes: some View {
        HStack(spacing: 5) {
            ForEach(AppearanceMode.allCases, id: \.self) { mode in
                let isChosen = model.appearance.mode == mode
                Button {
                    model.appearanceFocus = focus
                    model.appearance.mode = mode
                } label: {
                    Text(mode.title)
                        .font(Theme.mono(12))
                        .foregroundStyle(isChosen ? Theme.ground : Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30)
                        .background(isChosen ? Theme.ink : .clear, in: .rect(cornerRadius: 4))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(isChosen ? Theme.ink : Theme.line))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .focusRing(focus == .mode(mode))
                .focused($focus, equals: .mode(mode))
            }
        }
        .accessibilityRepresentation {
            Picker("Appearance", selection: $model.appearance.mode) {
                ForEach(AppearanceMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    private func palettes(_ title: String, isNight: Bool, choice: Binding<PaletteID>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PreferenceHeading(title: title).padding(.top, 22).padding(.bottom, 6)
            VStack(spacing: 0) {
                ForEach(PaletteID.all(isNight: isNight), id: \.self) { id in
                    PaletteRow(id: id, isChosen: choice.wrappedValue == id) {
                        model.appearanceFocus = focus
                        choice.wrappedValue = id
                    }
                    .focusRing(focus == .palette(id))
                    .focused($focus, equals: .palette(id))
                }
            }
            .accessibilityRepresentation {
                Picker(title, selection: choice) {
                    ForEach(PaletteID.all(isNight: isNight), id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.radioGroup)
            }
        }
    }
}

/// One palette to choose: a radio, its name (semibold when chosen) and its colours.
struct PaletteRow: View {
    let id: PaletteID
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 10) {
                Circle()
                    .strokeBorder(isChosen ? Theme.ink : Theme.inkMuted, lineWidth: isChosen ? 4 : 1)
                    .frame(width: 14, height: 14)
                Text(id.name).font(Theme.mono(13, isChosen ? .semibold : .regular))
                Spacer()
                PaletteStrip(palette: id.palette)
            }
            .frame(height: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// A palette's colours as it would show them, whatever the appearance in use: ground, panel, muted ink and ink
/// joined, then the accent apart. The first two carry the palette's line colour as a border, as the design does.
struct PaletteStrip: View {
    let palette: Palette

    var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: 0) {
                ForEach(
                    Array([palette.ground, palette.panel, palette.inkMuted, palette.ink].enumerated()), id: \.offset
                ) { _, rgb in
                    Theme.fixed(rgb).frame(width: 32)
                }
            }
            .clipShape(.rect(cornerRadius: 3))
            .overlay(alignment: .leading) {
                // Top, left and bottom around the first two swatches only: the right edge is clipped away.
                RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.fixed(palette.line))
                    .frame(width: 70)
                    .frame(width: 64, alignment: .leading)
                    .clipped()
            }
            Theme.fixed(palette.accent).frame(width: 31).clipShape(.rect(cornerRadius: 3))
        }
        .frame(height: 26)
        .accessibilityHidden(true)
    }
}

extension View {
    /// The design's keyboard focus: a two-point ink outline one point outside, instead of the system ring.
    ///
    /// - Parameter isFocused: Whether the view has keyboard focus.
    /// - Returns: The view, outlined when focused.
    func focusRing(_ isFocused: Bool) -> some View {
        focusEffectDisabled()
            .overlay {
                if isFocused {
                    RoundedRectangle(cornerRadius: 5).stroke(Theme.ink, lineWidth: 2).padding(-2)
                }
            }
    }
}
