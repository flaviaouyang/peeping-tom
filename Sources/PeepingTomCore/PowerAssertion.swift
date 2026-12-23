import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac from sleeping when idle, while held. The display may still sleep.
public protocol PowerAssertion: AnyObject {
    /// Holds the assertion, or gives the one already held a new reason.
    ///
    /// - Parameter reason: Why, as `pmset -g assertions` shows it.
    /// - Returns: Whether the assertion is held.
    @discardableResult
    func hold(reason: String) -> Bool

    /// Lets the Mac sleep again. Does nothing when nothing is held.
    func release()
}

/// macOS's `PreventUserIdleSystemSleep` assertion, at most one at a time. macOS drops it if the process ends.
public final class SystemPowerAssertion: PowerAssertion {
    typealias Create = (CFString, IOPMAssertionLevel, CFString, UnsafeMutablePointer<IOPMAssertionID>) -> IOReturn
    typealias Release = (IOPMAssertionID) -> IOReturn

    /// Errors that mean there is no such assertion left to release.
    private static let gone: Set<IOReturn> = [kIOReturnNotFound, kIOReturnBadArgument, kIOReturnInvalid]

    private let create: Create
    private let releaseID: Release
    private var id: IOPMAssertionID?
    private var reason = ""

    /// Creates one that holds nothing yet.
    public convenience init() {
        self.init(
            create: { IOPMAssertionCreateWithName($0, $1, $2, $3) }, release: { IOPMAssertionRelease($0) })
    }

    /// Stands in for macOS's calls in tests.
    init(create: @escaping Create, release: @escaping Release) {
        self.create = create
        releaseID = release
    }

    deinit { release() }

    @discardableResult
    public func hold(reason: String) -> Bool {
        if let id {
            if reason == self.reason { return true }
            let status = IOPMAssertionSetProperty(id, kIOPMAssertionNameKey as CFString, reason as CFString)
            if status == kIOReturnSuccess {
                self.reason = reason
            } else {
                NSLog("Peeping Tom couldn't update why the Mac is awake: error %d", status)
            }
            return true
        }
        var created = IOPMAssertionID(kIOPMNullAssertionID)
        let status = create(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason as CFString, &created)
        guard status == kIOReturnSuccess else {
            NSLog("Peeping Tom couldn't keep the Mac awake: error %d", status)
            return false
        }
        id = created
        self.reason = reason
        return true
    }

    public func release() {
        guard let id else { return }
        let status = releaseID(id)
        if status != kIOReturnSuccess {
            NSLog("Peeping Tom couldn't let the Mac sleep: error %d", status)
            // Kept, so that a later call can try again.
            guard Self.gone.contains(status) else { return }
        }
        self.id = nil
    }
}
