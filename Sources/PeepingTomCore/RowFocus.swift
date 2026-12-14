import Foundation

/// Which schedule row the pointer and the keyboard point at. Only one of the two shows at a time: a key press
/// dismisses the pointer's row, and pointing at a row clears the keyboard's.
///
/// After a key press the pointer is parked where it stood. Hover reports from that spot are ignored, so rows
/// sliding under a still pointer as the list scrolls don't take focus back; only real movement does.
public struct RowFocus: Equatable, Sendable {
    /// The row picked with the arrow keys, if any.
    public private(set) var keyboard: String?
    /// The row under the pointer, if any.
    public private(set) var pointer: String?
    /// Where the pointer stood at the last key press or scroll, until it moves.
    private var parkedAt: CGPoint?

    /// Creates a focus with no row picked.
    ///
    /// - Parameter keyboard: The row picked with the arrow keys, if any.
    public init(keyboard: String? = nil) {
        self.keyboard = keyboard
    }

    /// Moves the keyboard's row one step through `order`, dismissing the pointer's.
    ///
    /// From no row, down picks the first and up the last; at either end it stays put.
    ///
    /// - Parameters:
    ///   - step: -1 for up, 1 for down.
    ///   - order: Row identifiers in the order they are listed.
    ///   - location: Where the pointer is, in screen coordinates.
    public mutating func move(by step: Int, in order: [String], pointerAt location: CGPoint) {
        guard !order.isEmpty else { return }
        let current = keyboard.flatMap { order.firstIndex(of: $0) }
        let index = current.map { min(max($0 + step, 0), order.count - 1) } ?? (step > 0 ? 0 : order.count - 1)
        keyboard = order[index]
        park(at: location)
    }

    /// Records the row under the pointer. Pointing at a row clears the keyboard's. Ignored while the pointer is
    /// parked where it stood at the last key press or scroll.
    ///
    /// - Parameters:
    ///   - id: The row under the pointer, or `nil` when it leaves the rows.
    ///   - location: Where the pointer is, in screen coordinates.
    public mutating func hover(_ id: String?, pointerAt location: CGPoint) {
        if let parkedAt, parkedAt == location { return }
        parkedAt = nil
        pointer = id
        if id != nil { keyboard = nil }
    }

    /// Dismisses the pointer's row after the list scrolls, until the pointer moves.
    ///
    /// - Parameter location: Where the pointer is, in screen coordinates.
    public mutating func scrolled(pointerAt location: CGPoint) {
        park(at: location)
    }

    /// Forgets both rows, as when the list's contents change.
    public mutating func clear() {
        keyboard = nil
        pointer = nil
    }

    /// Forgets the pointer's row, as when the popover closes.
    public mutating func clearPointer() {
        pointer = nil
    }

    /// Forgets the keyboard's row, as when Esc clears the marker.
    public mutating func clearKeyboard() {
        keyboard = nil
    }

    /// Forgets either row once it is no longer listed, as after a refresh.
    ///
    /// - Parameter listed: Identifiers of the rows now listed.
    public mutating func keep(_ listed: Set<String>) {
        if let keyboard, !listed.contains(keyboard) { self.keyboard = nil }
        if let pointer, !listed.contains(pointer) { self.pointer = nil }
    }

    private mutating func park(at location: CGPoint) {
        pointer = nil
        parkedAt = location
    }
}
