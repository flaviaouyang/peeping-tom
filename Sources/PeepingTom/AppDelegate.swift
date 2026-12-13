import AppKit
import SwiftUI

/// Owns the status item and the popover it opens.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model = AppModel()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var lastClosed = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        popover.behavior = .transient
        // The palette is light only for now, so the popover's own chrome stays light too.
        popover.appearance = NSAppearance(named: .aqua)
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: PopoverView(model: model))

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "eye", accessibilityDescription: "Peeping Tom")
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        statusItem = item
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        // A transient popover closes on the click that reaches this button; don't reopen it.
        guard Date().timeIntervalSince(lastClosed) > 0.3 else { return }
        model.popoverDidOpen()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate()
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        lastClosed = Date()
        model.popoverDidClose()
    }
}
