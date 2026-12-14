import Foundation
import Testing

@testable import PeepingTom

/// A login item that keeps its state in memory and can refuse changes.
@MainActor
private final class FakeLoginItem {
    var isEnabled = false
    var refuses = false
    /// Accepts a change without making it, as macOS does while it waits for the user's approval.
    var waitsForApproval = false

    struct Refused: Error {}

    var item: LoginItem {
        LoginItem(
            isEnabled: { self.isEnabled },
            setEnabled: { enabled in
                if self.refuses { throw Refused() }
                if !self.waitsForApproval { self.isEnabled = enabled }
            })
    }
}

@MainActor
private func makeModel(_ name: String) throws -> (AppModel, UserDefaults, String) {
    let suite = "com.example.login-item.\(name).\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite), "Could not create test preferences")
    return (AppModel(loader: { [] }, defaults: defaults), defaults, suite)
}

@MainActor
@Test func withoutALoginItemTheSwitchIsHidden() throws {
    let (model, defaults, suite) = try makeModel("none")
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(model.opensAtLogin == nil)
    model.setOpensAtLogin(true)
    #expect(model.opensAtLogin == nil)
}

@MainActor
@Test func turningOpenAtLoginOnAndOffChangesTheLoginItem() throws {
    let (model, defaults, suite) = try makeModel("toggle")
    defer { defaults.removePersistentDomain(forName: suite) }
    let fake = FakeLoginItem()
    model.loginItem = fake.item
    #expect(model.opensAtLogin == false)
    model.setOpensAtLogin(true)
    #expect(fake.isEnabled && model.opensAtLogin == true)
    model.setOpensAtLogin(false)
    #expect(!fake.isEnabled && model.opensAtLogin == false)
}

@MainActor
@Test func aRefusedChangeLeavesTheSwitchAsItWas() throws {
    let (model, defaults, suite) = try makeModel("refused")
    defer { defaults.removePersistentDomain(forName: suite) }
    let fake = FakeLoginItem()
    fake.refuses = true
    model.loginItem = fake.item
    model.setOpensAtLogin(true)
    #expect(model.opensAtLogin == false)
}

@MainActor
@Test func openingThePopoverReadsAChangeMadeInSystemSettings() throws {
    let (model, defaults, suite) = try makeModel("reread")
    defer { defaults.removePersistentDomain(forName: suite) }
    let fake = FakeLoginItem()
    model.loginItem = fake.item
    fake.isEnabled = true
    model.popoverDidOpen()
    defer { model.popoverDidClose() }
    #expect(model.opensAtLogin == true)
}

@MainActor
@Test func aChangeWaitingForApprovalShowsAsOff() throws {
    let (model, defaults, suite) = try makeModel("approval")
    defer { defaults.removePersistentDomain(forName: suite) }
    let fake = FakeLoginItem()
    fake.waitsForApproval = true
    model.loginItem = fake.item
    model.setOpensAtLogin(true)
    #expect(model.opensAtLogin == false)
}

@Test func theSwitchIsOfferedOnlyForAnInstalledBundle() {
    let identifier = "com.example.app"
    #expect(LoginItem.isAvailable(identifier: identifier, path: "/Applications/Peeping Tom.app"))
    #expect(!LoginItem.isAvailable(identifier: nil, path: "/Users/you/peeping-tom/.build/debug"))
    #expect(!LoginItem.isAvailable(identifier: identifier, path: "/Volumes/Peeping Tom/Peeping Tom.app"))
    #expect(
        !LoginItem.isAvailable(
            identifier: identifier,
            path: "/private/var/folders/xy/T/AppTranslocation/0A1B/d/Peeping Tom.app"))
}
