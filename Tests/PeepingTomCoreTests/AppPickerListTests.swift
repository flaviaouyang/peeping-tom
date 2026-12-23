import Testing

@testable import PeepingTomCore

@Suite struct AppPickerListTests {
    private func app(_ name: String, _ identifier: String? = nil) -> KeepAwakeApp {
        KeepAwakeApp(bundleIdentifier: identifier ?? "com.example.\(name.lowercased())", name: name)
    }

    private func names(_ entries: [AppPickerList.Entry]) -> [String] { entries.map(\.app.name) }

    @Test func splitsOpenFromNotOpenInAlphabeticalOrder() {
        let list = AppPickerList(
            running: [app("Writer"), app("charts")], dockBundleIDs: [],
            installed: [app("Zebra"), app("Writer"), app("App 10"), app("charts"), app("App 9")], chosen: [])
        #expect(names(list.open) == ["charts", "Writer"])
        #expect(names(list.notOpen) == ["App 9", "App 10", "Zebra"])
        #expect(list.total == 5)
    }

    @Test func listsEachBundleIdentifierOnce() {
        let list = AppPickerList(
            running: [app("Writer"), app("Writer")], dockBundleIDs: [],
            installed: [app("Writer Copy", "com.example.writer"), app("Maps"), app("Maps 2", "com.example.maps")],
            chosen: [])
        #expect(names(list.open) == ["Writer"])
        #expect(names(list.notOpen) == ["Maps"])
        #expect(list.total == 2)
    }

    @Test func leavesOutBackgroundProcessesThatAreNotInstalled() {
        let list = AppPickerList(
            running: [app("Helper"), app("Elsewhere"), app("Menu")], dockBundleIDs: ["com.example.elsewhere"],
            installed: [app("Menu")], chosen: [])
        #expect(names(list.open) == ["Elsewhere", "Menu"])
        #expect(list.total == 2)
    }

    @Test func searchesNamesWhateverTheCaseOrAccents() {
        let installed = [app("Caf\u{00E9} Notes"), app("Recorder")]
        func list(_ query: String) -> AppPickerList {
            AppPickerList(
                running: [app("Recorder")], dockBundleIDs: [], installed: installed, chosen: [], query: query)
        }
        #expect(names(list(" CAFE ").notOpen) == ["Caf\u{00E9} Notes"])
        #expect(list("cafe").open.isEmpty)
        #expect(names(list("rec").open) == ["Recorder"])
        #expect(list("nothing").notOpen.isEmpty)
        #expect(list("nothing").total == 2)
        #expect(list("  ").notOpen.count == 1)
    }

    @Test func marksAppsAlreadyChosen() {
        let list = AppPickerList(
            running: [app("Writer")], dockBundleIDs: [], installed: [app("Writer"), app("Maps"), app("Zebra")],
            chosen: [app("Old name", "com.example.writer"), app("Maps")])
        #expect(list.open.map(\.isAdded) == [true])
        #expect(list.notOpen.map(\.isAdded) == [true, false])
    }
}
