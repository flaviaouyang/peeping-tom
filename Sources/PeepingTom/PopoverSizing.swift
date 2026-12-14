import AppKit
import SwiftUI

struct PopoverSizing {
    static let initial = CGSize(width: 360, height: 540)
    private static let minimum = CGSize(width: 360, height: 440)
    var anchor: CGFloat = 0
    var screen: CGRect = .zero

    var left: Bool { anchor > screen.midX }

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

    func fit(_ size: CGSize) -> CGSize {
        // Leave room for the popover arrow and the screen margins.
        CGSize(
            width: max(Self.minimum.width, min(screen.width - 32, size.width.rounded())),
            height: max(Self.minimum.height, min(screen.height - 32, size.height.rounded())))
    }

    func resized(_ start: CGSize, by delta: CGSize) -> CGSize {
        // The popover grows on both sides of its anchor until the far edge hits the screen.
        let clearance = max(0, min(anchor - screen.minX, screen.maxX - anchor) - 16)
        let reach = start.width - min(start.width / 2, clearance) + (left ? -delta.width : delta.width)
        return fit(CGSize(width: reach + min(reach, clearance), height: start.height - delta.height))
    }
}

private final class GripView: NSView {
    var model: AppModel?
    private var start: (point: CGPoint, size: CGSize)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let model, let window else { return }
        start = (window.convertPoint(toScreen: event.locationInWindow), model.popoverSize)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let model, let start, let window else { return }
        // Window coordinates move under the pointer while AppKit repositions the popover.
        let point = window.convertPoint(toScreen: event.locationInWindow)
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
            cursor: .frameResize(position: model?.sizing.left == true ? .bottomLeft : .bottomRight, directions: .all))
    }
}

private struct GripTarget: NSViewRepresentable {
    let model: AppModel

    func makeNSView(context: Context) -> GripView { GripView() }

    func updateNSView(_ view: GripView, context: Context) {
        view.model = model
    }
}

struct ResizeGrip: View {
    let model: AppModel

    var body: some View {
        Path { path in
            for offset in [CGFloat(5), 10] {
                path.move(to: CGPoint(x: 16 - offset, y: 16))
                path.addLine(to: CGPoint(x: 16, y: 16 - offset))
            }
        }
        .stroke(Theme.inkMuted, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        .scaleEffect(x: model.sizing.left ? -1 : 1, y: 1)
        .frame(width: 22, height: 22)
        .overlay { GripTarget(model: model) }
        .help("Drag to resize")
    }
}
