import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac, or its display too, from sleeping when idle, while held.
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

/// One of macOS's idle sleep assertions, at most one at a time. macOS drops it if the process ends.
public final class SystemPowerAssertion: PowerAssertion {
    typealias Create = (CFString, IOPMAssertionLevel, CFString, UnsafeMutablePointer<IOPMAssertionID>) -> IOReturn
    typealias Release = (IOPMAssertionID) -> IOReturn

    /// What an assertion keeps from sleeping.
    public enum Scope: Sendable {
        /// The Mac; its display may still sleep.
        case system
        /// The display, and with it the Mac.
        case display

        var type: String {
            switch self {
            case .system: kIOPMAssertionTypePreventUserIdleSystemSleep
            case .display: kIOPMAssertionTypePreventUserIdleDisplaySleep
            }
        }
    }

    /// Errors that mean there is no such assertion left to release.
    private static let gone: Set<IOReturn> = [kIOReturnNotFound, kIOReturnBadArgument, kIOReturnInvalid]

    private let scope: Scope
    private let create: Create
    private let releaseID: Release
    private var id: IOPMAssertionID?
    private var reason = ""

    /// Creates one that holds nothing yet.
    ///
    /// - Parameter scope: What it keeps from sleeping.
    public convenience init(_ scope: Scope) {
        self.init(
            scope, create: { IOPMAssertionCreateWithName($0, $1, $2, $3) }, release: { IOPMAssertionRelease($0) })
    }

    /// Stands in for macOS's calls in tests.
    init(_ scope: Scope = .system, create: @escaping Create, release: @escaping Release) {
        self.scope = scope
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
            scope.type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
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
