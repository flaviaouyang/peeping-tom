import Sparkle

/// Looks for a new version on GitHub and, once the user agrees, installs it and reopens the app, through Sparkle's
/// own windows.
///
/// Nothing starts before the first check, so the app makes no network connection until the user asks for one.
/// `Info.plist` holds the feed's address and the key that updates are signed with, and turns automatic checks off.
@MainActor
final class Updater {
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    /// Checks now, and says so when there is nothing new.
    func check() {
        controller.checkForUpdates(nil)
    }
}
