import AppKit
import PeepingTomCore
import SwiftUI

/// Owns the status item and the popover it opens.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model = AppModel(
        diskRecorder: { DiskRecorder() },
        usageReaders: [
            .claude: ClaudeUsageReader(), .antigravity: AntigravityUsageReader(), .chatGPT: CodexUsageReader(),
        ],
        powerAssertion: SystemPowerAssertion(.system), displayAssertion: SystemPowerAssertion(.display),
        systemEvents: WorkspaceEvents(), appDirectory: SystemAppDirectory())
    private let updater = Updater()
    private var statusItem: NSStatusItem?
    /// Redraws the status item when a limit it shows starts again.
    private var nextReset: Task<Void, Never>?
    /// Counts the status item's redraws, so only the latest one's observation acts.
    private var statusItemDraws = 0
    private let popover = NSPopover()
    private var lastClosed = Date.distantPast
    private var keyMonitor: Any?
    private var systemAppearance: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.mainMenu()
        popover.behavior = .transient
        popover.delegate = self
        let content = NSHostingController(rootView: PopoverView(model: model))
        popover.animates = false
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content

        model.closePopover = { [weak self] in self?.popover.performClose(nil) }
        if LoginItem.isAvailable(identifier: Bundle.main.bundleIdentifier, path: Bundle.main.bundlePath) {
            model.loginItem = .system
            model.updateInApp = { [updater] in updater.check() }
        }
        // Only the popover takes the appearance: the status item keeps following the menu bar.
        model.applyAppearanceMode = { [weak self] _ in self?.applyAppearance() }
        applyAppearance()
        // AppKit changes the app's appearance on the main thread, so the popover follows in the same pass.
        systemAppearance = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.applyAppearance() }
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        // A fixed name lets macOS remember where the icon was dragged, so menu bar managers such as Hidden Bar
        // don't keep putting it back in their hidden area.
        item.autosaveName = "io.github.flaviaouyang.peeping-tom.status-item"
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        statusItem = item
        updateStatusItem()

        // Last, since a click that launched the app is handed over at once and needs the status item.
        model.showPopover = { [weak self] in self?.showPopover() }
        // One notifier for both parts: the system takes only one delegate.
        let notifier = SystemNotifier { [weak self] in self?.model.open($0) }
        model.disk.notifier = notifier
        model.usage.notifier = notifier
        model.disk.startIfNeeded()
        model.usage.startIfNeeded()
        model.keepAwake.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.keepAwake.stop()
    }

    /// Draws the status item, and again whenever what it shows changes.
    private func updateStatusItem() {
        guard let statusItem else { return }
        statusItemDraws += 1
        let draw = statusItemDraws
        let usage = model.usage
        let (numbers, isAwake) = withObservationTracking {
            (
                UsageMenuBar(
                    isOn: usage.isOn, showsNumbers: usage.showsNumbers, vendors: usage.vendors, usage: usage.usage,
                    now: Date()), model.keepAwake.isAwake
            )
        } onChange: { [weak self] in
            // Called before the change is made, so the redraw waits for the next turn.
            Task { @MainActor in
                guard let self, self.statusItemDraws == draw else { return }
                self.updateStatusItem()
            }
        }
        MenuBarUsage.show(numbers, isAwake: isAwake, on: statusItem)
        nextReset?.cancel()
        nextReset = numbers?.nextReset.map { date in
            Task { [weak self] in
                guard (try? await Task.sleep(for: .seconds(date.timeIntervalSinceNow))) != nil else { return }
                self?.updateStatusItem()
            }
        }
    }

    /// A main menu with only an Edit menu, so the search field gets ⌘X, ⌘C, ⌘V, ⌘A, ⌘Z and ⇧⌘Z. An accessory app
    /// never shows it. The app's own shortcuts stay in the key monitor, which sees keys first, and can't be set to
    /// these keys.
    private static func mainMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let menu = NSMenu()
        // The first item is the application menu; it holds nothing, so ⌘Q stays the key monitor's.
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = NSMenu()
        menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        return menu
    }

    /// Gives the popover the chosen appearance. System mode takes the app's, which is macOS's own setting with
    /// any Increase Contrast variant: left unset, the popover would take the menu bar's, which can be dark over a
    /// dark wallpaper in light mode.
    private func applyAppearance() {
        popover.appearance = model.appearance.mode.appearance ?? NSApp.effectiveAppearance
    }

    @objc private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        // A transient popover closes on the click that reaches this button; don't reopen it.
        guard Date().timeIntervalSince(lastClosed) > 0.3 else { return }
        showPopover()
    }

    private func showPopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            NSApp.activate()
            popover.contentViewController?.view.window?.makeKey()
            return
        }
        if let window = button.window, let screen = window.screen ?? NSScreen.main {
            let anchor = window.convertToScreen(button.convert(button.bounds, to: nil)).midX
            model.preparePopover(anchor: anchor, screen: screen.visibleFrame)
        }
        model.popoverDidOpen()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate()
        popover.contentViewController?.view.window?.makeKey()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // While an input method is composing, Return, the arrows and Esc belong to it.
            if let input = event.window?.firstResponder as? NSTextInputClient, input.hasMarkedText() { return event }
            guard let self, let combo = KeyCombo(event) else { return event }
            return self.model.handle(combo, isRepeat: event.isARepeat) ? nil : event
        }
    }

    func popoverDidClose(_ notification: Notification) {
        lastClosed = Date()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        model.recordingAction = nil
        model.popoverDidClose()
    }
}

extension AppearanceMode {
    /// The AppKit appearance the mode forces, or `nil` for System, which follows macOS's own setting.
    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

extension KeyCombo {
    /// The combination a key press makes, or `nil` for a press with no usable key.
    ///
    /// Keys are named by key code where they have no character of their own, and characters are read without
    /// Shift, so ⇧⌘1 is stored and shown as such rather than as ⇧⌘!.
    ///
    /// - Parameter event: A key-down event.
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags
        var modifiers: Modifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        if let key = Self.named[event.keyCode] {
            self.init(key, modifiers)
            return
        }
        // Keys without a name of their own here, such as Help, type a private-use character: refuse them.
        guard let text = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers,
            !text.isEmpty, !text.unicodeScalars.contains(where: { (0xF700...0xF8FF).contains($0.value) })
        else { return nil }
        self.init(.character(text), modifiers)
    }

    /// The lower-case characters the current keyboard layout types without modifiers, asked of every key code
    /// the way ``init(_:)`` reads a press; empty if the layout can't be read.
    static func unmodifiedCharacters() -> Set<String> {
        Set(
            (0..<128).compactMap { (code: UInt16) -> String? in
                guard named[code] == nil,
                    let event = NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                        context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false,
                        keyCode: code)
                else { return nil }
                return event.characters(byApplyingModifiers: [])?.lowercased()
            })
    }

    /// Keys known by their key code, as `Events.h` numbers them.
    private static let named: [UInt16: Key] = [
        126: .up, 125: .down, 123: .left, 124: .right, 36: .returnKey, 76: .returnKey, 53: .escape, 48: .tab,
        49: .space, 51: .delete, 117: .forwardDelete, 115: .home, 119: .end, 116: .pageUp, 121: .pageDown,
        122: .function(1), 120: .function(2), 99: .function(3), 118: .function(4), 96: .function(5),
        97: .function(6), 98: .function(7), 100: .function(8), 101: .function(9), 109: .function(10),
        103: .function(11), 111: .function(12), 105: .function(13), 107: .function(14), 113: .function(15),
        106: .function(16), 64: .function(17), 79: .function(18), 80: .function(19), 90: .function(20),
    ]
}
