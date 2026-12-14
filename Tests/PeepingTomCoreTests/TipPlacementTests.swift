import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct TipPlacementTests {
    @Test func theTipGoesBelowTheRowWhenItFits() {
        #expect(TipPlacement.top(for: 100...144, height: 31, bottom: 300) == 147)
    }

    @Test func theTipGoesAboveTheRowNearTheBottom() {
        #expect(TipPlacement.top(for: 240...284, height: 31, bottom: 300) == 206)
        #expect(TipPlacement.top(for: 100...144, height: 31, bottom: 179) == 66)
    }
}
