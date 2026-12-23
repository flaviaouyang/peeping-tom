import AppKit
import PeepingTomCore
import SwiftUI

/// The end of Settings: the three ways to keep the Mac awake, each with what it needs while it is on.
struct KeepAwakeSettings: View {
    let model: AppModel
    @Bindable var monitor: KeepAwakeMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PreferenceHeading(title: "Keep awake").padding(.top, 12).padding(.bottom, 4)
            note("Stops your Mac from sleeping on its own. The display can still sleep.").padding(.bottom, 8)
            Toggle("Until I turn it off", isOn: $monitor.rules.isManualOn)
                .toggleStyle(InkSwitchStyle()).settingsLine()
            Toggle("While chosen apps are open", isOn: $monitor.rules.isAppsOn)
                .toggleStyle(InkSwitchStyle()).settingsLine()
            if monitor.rules.isAppsOn { apps.padding(.leading, 16) }
            Toggle("On a schedule", isOn: $monitor.rules.isScheduleOn)
                .toggleStyle(InkSwitchStyle()).settingsLine()
            if monitor.rules.isScheduleOn { schedule.padding(.leading, 16) }
            note("Works only while Peeping Tom is open. It can\u{2019}t wake a sleeping Mac.")
                .padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .settingsRule()
        }
    }

    private var apps: some View {
        VStack(spacing: 0) {
            ForEach(monitor.rules.apps, id: \.bundleIdentifier) { app in
                ChosenAppRow(
                    app: app, icon: model.appLibrary.icon(for: app),
                    isOpen: monitor.runningBundleIdentifiers.contains(app.bundleIdentifier)
                ) {
                    monitor.rules.apps.removeAll { $0 == app }
                }
            }
            Button {
                model.openAppPicker()
            } label: {
                HStack(spacing: 8) {
                    DialIcon.plus.view.frame(width: AppIcon.side)
                    Text("Add an app")
                    Spacer()
                    DialIcon.chevron.view
                }
                .settingsLine()
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private var schedule: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                ForEach(Weekday.allCases, id: \.self) { day in
                    DayToggle(day: day, isOn: monitor.rules.schedule.days.contains(day)) {
                        monitor.rules.schedule.toggle(day)
                    }
                }
            }
            HStack(spacing: 20) {
                TimeField(title: "From", value: monitor.rules.schedule.from, model: model) {
                    monitor.rules.schedule.from = $0
                }
                TimeField(
                    title: "To", value: monitor.rules.schedule.to, model: model,
                    hint: monitor.rules.schedule.endsNextDay ? "Ends the next day" : ""
                ) {
                    monitor.rules.schedule.to = $0
                }
            }
            note("At other times, your Mac\u{2019}s settings apply.")
        }
        .padding(.top, 8)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .settingsRule()
    }

    /// Small muted words, in lines 16 points tall as the design sets them.
    private func note(_ text: String) -> some View {
        Text(text).font(Theme.mono(12)).lineSpacing(1).foregroundStyle(Theme.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 1)
    }
}

/// An app's own icon at the size of a row, or an empty tile where there is none.
struct AppIcon: View {
    static let side: CGFloat = 18

    let image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: 5).fill(Theme.panel)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.inkMuted))
            }
        }
        .frame(width: Self.side, height: Self.side)
        .accessibilityHidden(true)
    }
}

/// A chosen app: whether it is open, and a cross that takes it off the list.
private struct ChosenAppRow: View {
    let app: KeepAwakeApp
    let icon: NSImage?
    let isOpen: Bool
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                AppIcon(image: icon)
                Text(app.name).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Text(isOpen ? "open" : "not open").font(Theme.mono(12)).foregroundStyle(Theme.inkMuted).fixedSize()
            }
            .accessibilityElement(children: .combine)
            Button(action: remove) {
                DialIcon.clear.view.frame(width: 16, height: 22, alignment: .trailing).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Remove from the list")
            .accessibilityLabel("Remove \(app.name)")
        }
        .settingsLine()
    }
}

/// A day of the schedule: filled with ink when chosen.
private struct DayToggle: View {
    let day: Weekday
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Text(day.shortName)
                .font(Theme.mono(12))
                .foregroundStyle(isOn ? Theme.ground : Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24)
                .background(isOn ? Theme.ink : .clear, in: .rect(cornerRadius: Theme.controlRadius))
                .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.ink))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(day.name, isOn: Binding(get: { isOn }, set: { _ in toggle() }))
        }
    }
}

/// A time to type, with its word before it. What is typed counts on Return, on leaving the field and on leaving
/// the page; anything that isn't a time puts the last one back.
private struct TimeField: View {
    let title: String
    let value: TimeOfDay
    let model: AppModel
    let hint: String
    let set: (TimeOfDay) -> Void
    private let draft: State<String>
    @FocusState private var isFocused: Bool

    init(
        title: String, value: TimeOfDay, model: AppModel, hint: String = "", set: @escaping (TimeOfDay) -> Void
    ) {
        self.title = title
        self.value = value
        self.model = model
        self.hint = hint
        self.set = set
        draft = State(initialValue: model.clock.time(value))
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title).accessibilityHidden(true)
            TextField(title, text: draft.projectedValue)
                .labelsHidden()
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.ink)
                .focused($isFocused)
                .padding(.horizontal, 4)
                .frame(width: 82, height: 24)
                .background(Theme.panel, in: .rect(cornerRadius: Theme.controlRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.controlRadius)
                        .strokeBorder(Theme.ink, lineWidth: isFocused ? 2 : 1)
                )
                .help(hint)
                .accessibilityHint(hint)
        }
        .onSubmit(commit)
        .onChange(of: isFocused) { _, focused in
            if focused {
                model.editedTimeField = title
            } else {
                commit()
                stopEditing()
            }
        }
        .onChange(of: value) { _, value in draft.wrappedValue = model.clock.time(value) }
        .onChange(of: model.clock) { _, clock in draft.wrappedValue = clock.time(value) }
        .onChange(of: model.isOpen) { _, isOpen in if !isOpen { commit() } }
        .onDisappear {
            commit()
            stopEditing()
        }
    }

    private func commit() {
        let time = TimeOfDay(draft.wrappedValue, style: model.clock, replacing: value) ?? value
        if time != value { set(time) }
        draft.wrappedValue = model.clock.time(time)
    }

    /// Gives Return back to the shortcuts, unless the other field has already taken over.
    private func stopEditing() {
        if model.editedTimeField == title { model.editedTimeField = nil }
    }
}

/// Choose an app: a search, the open apps, then the others. Clicking one adds it to the apps that keep the Mac
/// awake; the page stays, so several can be added.
struct AppPickerView: View {
    @Bindable var model: AppModel

    var body: some View {
        let library = model.appLibrary
        let list = model.appPickerList
        VStack(spacing: 0) {
            PageBar(title: "Choose an app") { model.back() }
            SearchField(
                prompt: library.installed == nil ? "Search apps" : "Search \(list.total) apps",
                text: $model.appSearchText, wantsFocus: $model.wantsSearchFocus
            )
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .pageColumn()
            if list.open.isEmpty, list.notOpen.isEmpty {
                nothing
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        section("Open now", list.open, top: 13)
                        section("Not open", list.notOpen, top: 15)
                    }
                    .padding(.horizontal, 12)
                    // Lets the last row scroll clear of the fade.
                    .padding(.bottom, 8)
                    .pageColumn()
                }
                .scrollIndicators(.never)
                .bottomFade()
                // The corner below the list belongs to the resize grip.
                .padding(.bottom, ResizeGrip.side)
            }
        }
        .font(Theme.mono(14))
        .task { await library.refresh() }
    }

    @ViewBuilder private var nothing: some View {
        let query = model.appSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            Notice(title: "No matches for \u{201C}\(query)\u{201D}", detail: "Search checks app names.") {
                DottedLink(title: "Clear search") {
                    model.appSearchText = ""
                    model.wantsSearchFocus = true
                }
            }
        } else if model.appLibrary.installed == nil {
            Notice(title: "Looking for apps\u{2026}", detail: "In your Applications folders.") { EmptyView() }
        } else {
            Notice(title: "No apps to choose", detail: "Open an app, or add one to your Applications folder.") {
                EmptyView()
            }
        }
    }

    @ViewBuilder private func section(
        _ title: String, _ entries: [AppPickerList.Entry], top: CGFloat
    ) -> some View {
        if !entries.isEmpty {
            SectionTitle(title: title) { SectionCount(count: entries.count, noun: "app") }
                .padding(.top, top)
            ForEach(entries) { entry in
                AppPickerRow(
                    entry: entry, icon: model.appLibrary.icon(for: entry.app), hasRule: entry.id != entries.first?.id
                ) {
                    model.choose(entry.app)
                }
            }
        }
    }
}

/// An app to choose: a plus that adds it, or "added".
private struct AppPickerRow: View {
    let entry: AppPickerList.Entry
    let icon: NSImage?
    /// Whether a hairline sets it off from the row above.
    let hasRule: Bool
    let choose: () -> Void

    var body: some View {
        // An added app has nothing left to do, so it is plain content: no button to focus or to press.
        if entry.isAdded {
            row
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(entry.app.name)
                .accessibilityValue("Added")
        } else {
            Button(action: choose) { row.contentShape(.rect) }
                .buttonStyle(.plain)
                .accessibilityLabel(entry.app.name)
                .accessibilityHint("Adds it to the apps that keep your Mac awake")
        }
    }

    private var row: some View {
        HStack(spacing: 8) {
            AppIcon(image: icon)
            Text(entry.app.name).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            if entry.isAdded {
                Text("added").font(Theme.mono(12)).foregroundStyle(Theme.inkMuted).fixedSize()
            } else {
                DialIcon.plus.view
            }
        }
        .settingsLine(hasRule: hasRule)
    }
}
