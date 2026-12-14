import AppKit
import PeepingTomCore
import SwiftUI

/// Owns the status item and the popover it opens.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model = AppModel()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var lastClosed = Date.distantPast
    private var keyMonitor: Any?
    private var systemAppearance: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ notification: Notification) {
        popover.behavior = .transient
        popover.delegate = self
        let content = NSHostingController(rootView: PopoverView(model: model))
        popover.animates = false
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content

        model.closePopover = { [weak self] in self?.popover.performClose(nil) }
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
        item.button?.image = DialIcon.watch.templateImage(description: "Peeping Tom")
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        statusItem = item
    }

    /// Gives the popover the chosen appearance. System mode takes the app's, which is macOS's own setting: left
    /// unset, the popover would take the menu bar's, which can be dark over a dark wallpaper in light mode.
    private func applyAppearance() {
        let system = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) ?? .aqua
        popover.appearance = model.appearance.mode.appearance ?? NSAppearance(named: system)
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        // A transient popover closes on the click that reaches this button; don't reopen it.
        guard Date().timeIntervalSince(lastClosed) > 0.3 else { return }
        if let window = button.window, let screen = window.screen ?? NSScreen.main {
            let anchor = window.convertToScreen(button.convert(button.bounds, to: nil)).midX
            model.preparePopover(anchor: anchor, screen: screen.visibleFrame)
        }
        model.popoverDidOpen()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate()
        popover.contentViewController?.view.window?.makeKey()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let combo = KeyCombo(event) else { return event }
            return self.model.handle(combo) ? nil : event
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
    /// - Parameter event: A key-down event.
    init?(_ event: NSEvent) {
        let named: [UInt16: Key] = [
            126: .up, 125: .down, 123: .left, 124: .right, 36: .returnKey, 76: .returnKey, 53: .escape, 48: .tab,
            49: .space, 51: .delete,
        ]
        let flags = event.modifierFlags
        var modifiers: Modifiers = []
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.command) { modifiers.insert(.command) }
        if let key = named[event.keyCode] {
            self.init(key, modifiers)
        } else if let text = event.charactersIgnoringModifiers, !text.isEmpty {
            self.init(.character(text), modifiers)
        } else {
            return nil
        }
    }
}
