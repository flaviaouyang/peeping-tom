import ServiceManagement

/// Peeping Tom's own login item. With installing an update (``Updater``), the one thing it writes outside its
/// preferences, and only when asked to.
struct LoginItem {
    /// Whether the app opens at login.
    var isEnabled: () -> Bool
    /// Turns opening at login on or off.
    var setEnabled: (Bool) throws -> Void

    /// Whether an app at this path can have a login item and update itself: it runs as a bundle (not unbundled, as
    /// `swift run` does) and from where it was installed, not from the disk image or a copy macOS moved aside on
    /// first launch.
    ///
    /// - Parameters:
    ///   - identifier: The app's bundle identifier, nil when it runs unbundled.
    ///   - path: Where the app's bundle is.
    /// - Returns: Whether to offer both.
    static func isAvailable(identifier: String?, path: String) -> Bool {
        identifier != nil && !path.hasPrefix("/Volumes/") && !path.contains("/AppTranslocation/")
    }

    /// The app's entry in the system's login items. When macOS wants the user's approval first, it opens Login
    /// Items in System Settings.
    static var system: LoginItem {
        LoginItem(
            isEnabled: { SMAppService.mainApp.status == .enabled },
            setEnabled: { enable in
                guard enable else { return try SMAppService.mainApp.unregister() }
                // Registering throws while approval is pending, so check afterwards either way.
                defer {
                    if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
                }
                try SMAppService.mainApp.register()
            })
    }
}
