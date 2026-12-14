import Foundation
import Testing

@testable import PeepingTomCore

@Suite struct TipPlacementTests {
    @Test func theTipGoesBelowTheRowWhenItFits() {
        #expect(TipPlacement(row: 100...144, height: 31, bottom: 300) == TipPlacement(top: 147, height: 31))
    }

    @Test func theTipGoesAboveTheRowNearTheBottom() {
        #expect(TipPlacement(row: 240...284, height: 31, bottom: 300) == TipPlacement(top: 206, height: 31))
        #expect(TipPlacement(row: 100...144, height: 31, bottom: 179) == TipPlacement(top: 66, height: 31))
    }

    @Test func aTipTallerThanEitherSideIsCutToTheRoomierOne() {
        #expect(TipPlacement(row: 100...144, height: 400, bottom: 300) == TipPlacement(top: 147, height: 152))
        #expect(TipPlacement(row: 200...244, height: 400, bottom: 300) == TipPlacement(top: 0, height: 197))
    }
}

extension TipPlacement {
    fileprivate init(top: CGFloat, height: CGFloat) {
        self.init(row: 0...0, height: 0, bottom: 0)
        self.top = top
        self.height = height
    }
}
