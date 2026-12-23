import AppKit
import PeepingTomCore
import Testing

@testable import PeepingTom

@MainActor
private final class FakeDirectory: AppDirectory {
    let dockBundleIDs: Set<String> = ["com.example.exporter"]
    private(set) var iconReads = 0

    nonisolated func installedApps() -> [KeepAwakeApp] {
        [KeepAwakeApp(bundleIdentifier: "com.example.backup", name: "Backup Tool")]
    }

    func icon(for bundleIdentifier: String) -> NSImage? {
        iconReads += 1
        return nil
    }
}

@MainActor
private final class OpenApps: SystemEvents {
    let runningApps = [KeepAwakeApp(bundleIdentifier: "com.example.exporter", name: "Video Exporter")]
    func start(onChange: @escaping @MainActor () -> Void) {}
    func stop() {}
}

@MainActor
@Suite struct AppPickerModelTests {
    private let directory = FakeDirectory()
    private let exporter = KeepAwakeApp(bundleIdentifier: "com.example.exporter", name: "Video Exporter")
    private let model: AppModel

    init() {
        let suite = "com.example.app-picker.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        model = AppModel(
            loader: { [] }, defaults: defaults, clock: .twentyFourHour, systemEvents: OpenApps(),
            appDirectory: directory)
        model.keepAwake.start()
    }

    @Test func listsOpenAndInstalledAppsOnceFound() async {
        #expect(model.appLibrary.installed == nil)
        #expect(model.appPickerList.open.map(\.app) == [exporter])

        await model.appLibrary.refresh()

        #expect(model.appPickerList.notOpen.map(\.app.name) == ["Backup Tool"])
    }

    @Test func choosingAnAppAddsItOnceAndKeepsTheMacAwake() {
        model.keepAwake.rules.isAppsOn = true
        #expect(model.awakeFooter == nil)

        model.choose(exporter)
        model.choose(KeepAwakeApp(bundleIdentifier: exporter.bundleIdentifier, name: "Another name"))

        #expect(model.keepAwake.rules.apps == [exporter])
        #expect(model.appPickerList.open.map(\.isAdded) == [true])
        #expect(model.awakeFooter?.reason == "awake: Video Exporter")

        model.awakeFooter?.turnOff()
        #expect(model.awakeFooter == nil)
        #expect(!model.keepAwake.rules.isAppsOn)
        #expect(model.keepAwake.rules.apps == [exporter])
    }

    @Test func backAndEscapeReturnToSettingsWhereItWas() {
        model.screen = .settings
        model.settingsScrollOffset = 300
        model.appSearchText = "old"
        model.openAppPicker()
        #expect(model.screen == .chooseApp)
        #expect(model.appSearchText.isEmpty)
        #expect(model.wantsSearchFocus)

        #expect(model.handle(KeyCombo(.escape)))
        #expect(model.screen == .settings)
        #expect(model.settingsScrollOffset == 300)

        model.back()
        model.screen = .settings
        #expect(model.settingsScrollOffset == 0)
    }

    @Test func searchStaysOnThePageThatHasItsOwn() {
        model.openAppPicker()
        model.wantsSearchFocus = false
        model.perform(.search)
        #expect(model.screen == .chooseApp)
        #expect(model.wantsSearchFocus)
    }

    @Test func returnReachesATimeBeingTyped() {
        model.screen = .settings
        #expect(model.handle(KeyCombo(.returnKey)))
        model.editedTimeField = "From"
        #expect(!model.handle(KeyCombo(.returnKey)))
        #expect(model.handle(KeyCombo(.escape)))
    }

    @Test func readsEachIconOnce() {
        #expect(model.appLibrary.icon(for: exporter) == nil)
        #expect(model.appLibrary.icon(for: exporter) == nil)
        #expect(directory.iconReads == 1)
    }

    @Test func findsAppBundlesInAFolderAndItsSubfolders() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "apps-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        for (path, identifier) in [
            ("One.app", "com.example.one"), ("Utilities/Two.app", "com.example.two"),
            ("One.app/Contents/Inner.app", "com.example.inner"), ("Deep/Deeper/Three.app", "com.example.three"),
        ] {
            let contents = folder.appending(path: "\(path)/Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            let info = ["CFBundleIdentifier": identifier, "CFBundlePackageType": "APPL"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: contents.appending(path: "Info.plist"))
        }
        let missing = folder.appending(path: "Missing")

        let found = SystemAppDirectory.apps(in: [folder, missing]).sorted { $0.name < $1.name }

        #expect(
            found == [
                KeepAwakeApp(bundleIdentifier: "com.example.one", name: "One"),
                KeepAwakeApp(bundleIdentifier: "com.example.two", name: "Two"),
            ])
    }
}
