import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct RowFocusTests {
    private let order = ["a", "b", "c"]
    private let still = CGPoint(x: 10, y: 10)
    private let moved = CGPoint(x: 11, y: 10)

    @Test func keysStartAtEitherEndAndStopThere() {
        var down = RowFocus()
        down.move(by: 1, in: order, pointerAt: still)
        #expect(down.keyboard == "a")
        down.move(by: -1, in: order, pointerAt: still)
        #expect(down.keyboard == "a")

        var up = RowFocus()
        up.move(by: -1, in: order, pointerAt: still)
        #expect(up.keyboard == "c")
        up.move(by: 1, in: order, pointerAt: still)
        #expect(up.keyboard == "c")
        up.move(by: -1, in: order, pointerAt: still)
        #expect(up.keyboard == "b")
    }

    @Test func aRowThatLeftTheListRestartsFromTheEnd() {
        var focus = RowFocus(keyboard: "gone")
        focus.move(by: 1, in: order, pointerAt: still)
        #expect(focus.keyboard == "a")
        focus.move(by: 1, in: [], pointerAt: still)
        #expect(focus.keyboard == "a")
    }

    @Test func pointingClearsTheKeyboardAndKeysDismissThePointer() {
        var focus = RowFocus(keyboard: "a")
        focus.hover("b", pointerAt: still)
        #expect(focus == RowFocus().hovering("b"))
        focus.move(by: 1, in: order, pointerAt: still)
        #expect(focus.keyboard == "a")
        #expect(focus.pointer == nil)
    }

    @Test func aStillPointerDoesNotTakeFocusBack() {
        var focus = RowFocus()
        focus.move(by: 1, in: order, pointerAt: still)
        focus.move(by: 1, in: order, pointerAt: still)
        // The list scrolls and another row slides under the pointer, which hasn't moved.
        focus.hover("c", pointerAt: still)
        focus.hover(nil, pointerAt: still)
        focus.hover("a", pointerAt: still)
        #expect(focus.keyboard == "b")
        #expect(focus.pointer == nil)

        focus.hover("a", pointerAt: moved)
        #expect(focus.keyboard == nil)
        #expect(focus.pointer == "a")
    }

    @Test func scrollingDismissesThePointerUntilItMoves() {
        var focus = RowFocus()
        focus.hover("a", pointerAt: still)
        focus.scrolled(pointerAt: still)
        #expect(focus.pointer == nil)
        focus.hover("b", pointerAt: still)
        #expect(focus.pointer == nil)
        focus.hover("b", pointerAt: moved)
        #expect(focus.pointer == "b")
    }

    @Test func leavingTheRowsKeepsTheKeyboardRow() {
        var focus = RowFocus(keyboard: "a")
        focus.hover(nil, pointerAt: moved)
        #expect(focus.keyboard == "a")
        focus.clear()
        #expect(focus == RowFocus())
    }
}

@Suite struct RowFocusClearingTests {
    @Test func escClearsOnlyTheKeyboardRow() {
        var focus = RowFocus(keyboard: "a")
        focus.clearKeyboard()
        #expect(focus == RowFocus())
    }

    @Test func rowsThatLeftTheListAreForgotten() {
        var focus = RowFocus(keyboard: "a")
        focus.keep(["a", "b"])
        #expect(focus.keyboard == "a")
        focus.keep(["b"])
        #expect(focus.keyboard == nil)

        focus.hover("c", pointerAt: .zero)
        focus.keep(["c"])
        #expect(focus.pointer == "c")
        focus.keep([])
        #expect(focus.pointer == nil)
    }
}

extension RowFocus {
    fileprivate func hovering(_ id: String) -> RowFocus {
        var copy = self
        copy.hover(id, pointerAt: .zero)
        return copy
    }
}
