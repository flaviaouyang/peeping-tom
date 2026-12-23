import Foundation
import IOKit.pwr_mgt
import Testing

@testable import PeepingTomCore

/// Stands in for macOS: hands out IDs and answers releases as told.
private final class FakeSystem {
    var releaseStatus = kIOReturnSuccess
    private(set) var created: [IOPMAssertionID] = []
    private(set) var released: [IOPMAssertionID] = []

    func assertion() -> SystemPowerAssertion {
        SystemPowerAssertion(
            create: { [self] _, _, _, id in
                id.pointee = IOPMAssertionID(created.count + 1)
                created.append(id.pointee)
                return kIOReturnSuccess
            },
            release: { [self] id in
                released.append(id)
                return releaseStatus
            })
    }
}

@Suite struct PowerAssertionTests {
    @Test func aFailedReleaseKeepsTheAssertionToTryAgain() {
        let system = FakeSystem()
        let assertion = system.assertion()
        assertion.hold(reason: "test")

        system.releaseStatus = kIOReturnError
        assertion.release()
        assertion.hold(reason: "test")
        #expect(system.created == [1])

        system.releaseStatus = kIOReturnSuccess
        assertion.release()
        assertion.release()
        #expect(system.released == [1, 1])
        assertion.hold(reason: "test")
        #expect(system.created == [1, 2])
    }

    @Test(arguments: [kIOReturnNotFound, kIOReturnBadArgument, kIOReturnInvalid])
    func anAssertionThatIsGoneIsForgotten(status: IOReturn) {
        let system = FakeSystem()
        let assertion = system.assertion()
        assertion.hold(reason: "test")

        system.releaseStatus = status
        assertion.release()
        assertion.release()
        #expect(system.released == [1])
        assertion.hold(reason: "test")
        #expect(system.created == [1, 2])
    }
}
