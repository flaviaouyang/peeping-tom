import CoreGraphics
import Testing

@testable import PeepingTomCore

@Suite struct PathDataTests {
    @Test func readsAbsoluteMovesLinesAndAxisSteps() {
        let paths = PathData.subpaths("M1 9L9 1M2 1H9V8")
        #expect(
            paths == [
                .init(points: [CGPoint(x: 1, y: 9), CGPoint(x: 9, y: 1)], isClosed: false),
                .init(points: [CGPoint(x: 2, y: 1), CGPoint(x: 9, y: 1), CGPoint(x: 9, y: 8)], isClosed: false),
            ])
    }

    @Test func relativeCommandsRepeatAndPackedNumbersSplit() {
        let paths = PathData.subpaths("M8 2h4l.6 2.3 2.1-1v-.5Z")
        #expect(paths?.count == 1)
        #expect(paths?[0].isClosed == true)
        let points = paths?[0].points ?? []
        let expected: [(CGFloat, CGFloat)] = [(8, 2), (12, 2), (12.6, 4.3), (14.7, 3.3), (14.7, 2.8)]
        #expect(points.count == expected.count)
        for (point, (x, y)) in zip(points, expected) {
            #expect(abs(point.x - x) < 1e-9 && abs(point.y - y) < 1e-9)
        }
    }

    @Test func pairsAfterAMoveAreLines() {
        #expect(PathData.subpaths("M0 0 4 0 4 4")?[0].points.count == 3)
    }

    @Test(arguments: ["M0 0C1 1 2 2 3 3", "L1 1", "M0", "M0 0Q1 1 2 2", "M1 x2"])
    func rejectsWhatItCannotDraw(data: String) {
        #expect(PathData.subpaths(data) == nil)
    }
}
