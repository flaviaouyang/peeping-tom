import PeepingTomCore
import SwiftUI

/// The head of every part: the title and settings, then the tabs and the date.
struct PopoverHeader: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Peeping Tom").font(Theme.display(26, .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    model.perform(.settings)
                } label: {
                    DialIcon.settings.view
                }
                .buttonStyle(IconButtonStyle())
                .help("Settings (\(model.shortcuts.combo(for: .settings).display))")
                .accessibilityLabel("Settings")
            }
            HStack {
                PartTabs(model: model)
                Spacer()
                HStack(spacing: 7) {
                    DialIcon.calendar.view
                    Text(Self.dateLabel(model.now, calendar: model.calendar))
                }
            }
            .font(Theme.mono(14, .medium))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    /// "Sat 13 Dec", in the Gregorian calendar whatever the user's.
    private static func dateLabel(_ date: Date, calendar: Calendar) -> String {
        date.formatted(
            Date.FormatStyle(
                locale: Locale(identifier: "en_GB"), calendar: Calendar(identifier: .gregorian),
                timeZone: calendar.timeZone
            )
            .weekday(.abbreviated).day(.defaultDigits).month(.abbreviated))
    }
}

/// Jobs, Disk and Usage side by side: each word in its part's colour, and the one shown filled with it.
private struct PartTabs: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PartTab.allCases, id: \.self) { tab in
                if tab != .jobs { Rectangle().fill(Theme.ink).frame(width: 1) }
                let isShown = tab == model.tab
                let tone = model.tone(of: tab)
                Button {
                    model.screen = tab.screen
                } label: {
                    Text(tab.title)
                        .foregroundStyle(isShown ? Theme.ground : tone.color)
                        .padding(.horizontal, 7)
                        .frame(height: 20)
                        .background(isShown ? tone.color : .clear)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityValue(tone.spoken)
                .accessibilityAddTraits(isShown ? .isSelected : [])
            }
        }
        .padding(1)
        .frame(height: 22)
        .background(Theme.panel)
        .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.ink))
        .clipShape(.rect(cornerRadius: Theme.controlRadius))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Parts")
    }
}

extension PartTone {
    /// The tab's colour.
    fileprivate var color: Color {
        switch self {
        case .plain: Theme.ink
        case .well: Theme.running
        case .attention: Theme.failed
        case .none: Theme.inkMuted
        }
    }

    /// What VoiceOver says of the colour.
    fileprivate var spoken: String {
        switch self {
        case .plain: ""
        case .well: "Nothing unusual"
        case .attention: "Needs attention"
        case .none: "No reading"
        }
    }
}
