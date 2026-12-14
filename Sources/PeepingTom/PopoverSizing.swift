import AppKit
import SwiftUI

/// Where the popover opens and how big it may get: its anchor on the menu bar and the screen it opens on.
struct PopoverSizing {
    /// The size on first launch.
    static let initial = CGSize(width: 360, height: 540)
    /// The smallest size the layout allows.
    static let minimum = CGSize(width: 360, height: 440)
    /// How far one step of the accessibility resize action changes each side.
    static let step: CGFloat = 40
    /// Horizontal centre of the status item, in screen coordinates.
    var anchor: CGFloat = 0
    /// Visible frame of the screen the popover opens on; empty until the popover first opens.
    var screen: CGRect = .zero

    /// Whether the grip sits on the bottom-left corner, because more of the screen lies left of the anchor.
    var gripOnLeft: Bool { anchor > screen.midX }

    /// The size saved by an earlier drag, an old preset migrated to its size, or the initial size.
    ///
    /// - Parameter defaults: The preferences to read.
    /// - Returns: The remembered size, not yet fitted to a screen.
    static func saved(in defaults: UserDefaults) -> CGSize {
        if let pair = defaults.array(forKey: "popoverSize") as? [Double], pair.count == 2,
            pair.allSatisfy({ $0.isFinite && $0 > 0 })
        {
            return CGSize(width: pair[0], height: pair[1])
        }
        switch defaults.string(forKey: "popoverSize") {
        case "small": return minimum
        case "large": return CGSize(width: 420, height: 720)
        default: return initial
        }
    }

    /// The size rounded to whole points and kept between the minimum and the screen.
    ///
    /// - Parameter size: A wanted size.
    /// - Returns: The size to show; `size` itself, rounded, when no screen is known.
    func fit(_ size: CGSize) -> CGSize {
        guard !screen.isEmpty else {
            return CGSize(
                width: max(Self.minimum.width, size.width.rounded()),
                height: max(Self.minimum.height, size.height.rounded()))
        }
        // Leave room for the popover arrow and the screen margins.
        return CGSize(
            width: max(Self.minimum.width, min(screen.width - 32, size.width.rounded())),
            height: max(Self.minimum.height, min(screen.height - 32, size.height.rounded())))
    }

    /// The size after dragging the grip, keeping the grip under the pointer.
    ///
    /// - Parameters:
    ///   - start: The size when the drag began.
    ///   - delta: How far the pointer has moved since then, in screen coordinates (y up).
    /// - Returns: The fitted new size.
    func resized(_ start: CGSize, by delta: CGSize) -> CGSize {
        // The popover grows on both sides of its anchor until the far edge hits the screen.
        let clearance = max(0, min(anchor - screen.minX, screen.maxX - anchor) - 16)
        let reach = start.width - min(start.width / 2, clearance) + (gripOnLeft ? -delta.width : delta.width)
        return fit(CGSize(width: reach + min(reach, clearance), height: start.height - delta.height))
    }
}

private final class GripView: NSView {
    var model: AppModel?
    private var start: (point: CGPoint, size: CGSize)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // The global pointer position, not the event's window location: the window moves while the popover resizes,
    // so a window-relative point from a queued event would count the resize twice.
    override func mouseDown(with event: NSEvent) {
        guard let model else { return }
        start = (NSEvent.mouseLocation, model.popoverSize)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let model, let start else { return }
        let point = NSEvent.mouseLocation
        let delta = CGSize(width: point.x - start.point.x, height: point.y - start.point.y)
        model.popoverSize = model.sizing.resized(start.size, by: delta)
    }

    override func mouseUp(with event: NSEvent) {
        if let start, let model, start.size != model.popoverSize { model.savePopoverSize() }
        start = nil
    }

    override func resetCursorRects() {
        addCursorRect(
            bounds,
            cursor: .frameResize(
                position: model?.sizing.gripOnLeft == true ? .bottomLeft : .bottomRight, directions: .all))
    }
}

private struct GripTarget: NSViewRepresentable {
    let model: AppModel

    func makeNSView(context: Context) -> GripView {
        let view = GripView()
        view.toolTip = "Drag to resize"
        return view
    }

    func updateNSView(_ view: GripView, context: Context) {
        view.model = model
        view.window?.invalidateCursorRects(for: view)
    }
}

/// The corner grip that resizes the popover, on the corner facing the larger part of the screen.
struct ResizeGrip: View {
    /// The grip's side; pages without a footer leave this much room below their content, so their last control
    /// can scroll clear of it.
    static let side: CGFloat = 22

    let model: AppModel

    var body: some View {
        Path { path in
            for offset in [CGFloat(5), 10] {
                path.move(to: CGPoint(x: 16 - offset, y: 16))
                path.addLine(to: CGPoint(x: 16, y: 16 - offset))
            }
        }
        .stroke(Theme.inkMuted, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        .scaleEffect(x: model.sizing.gripOnLeft ? -1 : 1, y: 1)
        .frame(width: Self.side, height: Self.side)
        .overlay { GripTarget(model: model) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Popover size")
        .accessibilityValue("\(Int(model.popoverSize.width)) by \(Int(model.popoverSize.height)) points")
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? PopoverSizing.step : -PopoverSizing.step
            model.popoverSize = model.sizing.fit(
                CGSize(width: model.popoverSize.width + step, height: model.popoverSize.height + step))
            model.savePopoverSize()
        }
    }
}
