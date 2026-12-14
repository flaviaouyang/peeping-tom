import Testing

@testable import PeepingTomCore

@Suite struct PathLinesTests {
    private let plist = "~/Library/LaunchAgents/com.example.sync-notes.plist"

    @Test func aPathThatFitsStaysWhole() {
        #expect(PathLines.lines(plist, columns: plist.count) == [plist])
        #expect(PathLines.lines("~/Library/Logs/notesync.log", columns: 46) == ["~/Library/Logs/notesync.log"])
    }

    @Test func aLongPathBreaksAfterItsFolder() {
        #expect(PathLines.lines(plist, columns: 46) == ["~/Library/LaunchAgents/", "com.example.sync-notes.plist"])
    }

    @Test func aLongFolderBreaksAfterASeparator() {
        let path = "/Applications/Example.app/Contents/MacOS/updater"
        #expect(PathLines.lines(path, columns: 30) == ["/Applications/Example.app/", "Contents/MacOS/", "updater"])
    }

    @Test func aNameWiderThanTheColumnIsCutByCharacters() {
        #expect(
            PathLines.lines("~/Logs/a-very-long-file-name.log", columns: 12)
                == ["~/Logs/", "a-very-long-", "file-name.lo", "g"])
        #expect(PathLines.lines("no-folder-here", columns: 5) == ["no-fo", "lder-", "here"])
        #expect(PathLines.lines("/root-file.log", columns: 6) == ["/root-", "file.l", "og"])
    }

    @Test func aCutNeverStartsALineWithAHyphen() {
        #expect(
            PathLines.lines("~/Logs/abcdefghijk-lmn.log", columns: 11) == ["~/Logs/", "abcdefghij", "k-lmn.log"])
        #expect(PathLines.lines("abcde-fgh", columns: 5) == ["abcd", "e-fgh"])
        let path = "~/Library/Logs/com.example.a-b-c-d-e-f-sync-notes-and-more.log"
        for columns in 2...60 {
            let lines = PathLines.lines(path, columns: columns)
            #expect(lines.joined() == path)
            #expect(lines.allSatisfy { $0.count <= columns && !$0.hasPrefix("-") }, "\(columns) columns: \(lines)")
        }
    }

    @Test func linesJoinToThePath() {
        for columns in 1...60 {
            #expect(PathLines.lines(plist, columns: columns).joined() == plist)
        }
    }
}
