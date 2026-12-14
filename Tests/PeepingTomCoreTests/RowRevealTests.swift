import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct RowRevealTests {
    // A 200 pt list with a 28 pt fade, over 1000 pt of rows: rows must end by offset + 164.
    private let reveal = RowReveal(fade: 28)

    private func offset(_ row: ClosedRange<CGFloat>, at offset: CGFloat, isFirst: Bool = false) -> CGFloat? {
        reveal.offset(for: row, isFirst: isFirst, offset: offset, viewport: 200, content: 1000)
    }

    @Test func aRowClearOfBothEdgesStays() {
        #expect(offset(100...144, at: 0) == nil)
        #expect(offset(8...52, at: 0) == nil)
        #expect(offset(120...164, at: 0) == nil)
    }

    @Test func aRowUnderTheFadeRisesEightPointsAboveIt() {
        #expect(offset(150...194, at: 0) == 30)
        #expect(offset(400...444, at: 100) == 280)
    }

    @Test func aRowAboveTheTopComesDownEightPointsBelowIt() {
        #expect(offset(100...144, at: 120) == 92)
    }

    @Test func theFirstRowScrollsToTheTop() {
        #expect(offset(40...84, at: 30, isFirst: true) == 0)
        #expect(offset(40...84, at: 0, isFirst: true) == nil)
    }

    @Test func theOffsetStaysWithinTheContent() {
        #expect(offset(950...994, at: 700) == 800)
        #expect(offset(950...994, at: 800) == nil)
        #expect(offset(2...46, at: 3) == 0)
    }
}
