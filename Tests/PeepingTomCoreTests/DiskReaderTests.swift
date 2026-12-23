import Darwin
import Testing

@testable import PeepingTomCore

@Suite struct SystemDiskReaderTests {
    @Test func theDriverStandsInWhenSMARTGivesNothing() {
        #expect(SystemDiskReader.counter(smart: { 5 }, driver: { 9 }) == DiskCounter(source: .smart, bytes: 5))
        #expect(SystemDiskReader.counter(smart: { nil }, driver: { 9 }) == DiskCounter(source: .driver, bytes: 9))
        #expect(SystemDiskReader.counter(smart: { nil }, driver: { nil }) == nil)
    }

    @Test func thisProcessIsAmongThoseRead() {
        let own = SystemDiskReader.processes().first { $0.key.hasPrefix("\(getpid()):") }
        #expect(own?.name.isEmpty == false)
    }
}
