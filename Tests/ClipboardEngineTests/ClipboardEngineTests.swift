import ClipboardEngine
import Foundation
import Testing

@Suite("ClipboardEngine Bootstrap")
struct ClipboardEngineBootstrapTests {
    @Test("Default polling interval matches Sub-PRD 04 0.35s specification")
    func defaultPollingIntervalMatchesSpec() async {
        let service = ClipboardService()
        let interval = await service.pollingIntervalSeconds
        #expect(abs(interval - 0.35) < 0.001)
    }
}
