import AIEngine
import XCTest

final class AIEngineTests: XCTestCase {
    func testProviderKinds() {
        XCTAssertEqual(AIProviderKind.allCases.count, 6)
        XCTAssertFalse(AIStreamChunk(deltaText: "hello").isFinished)
    }
}
