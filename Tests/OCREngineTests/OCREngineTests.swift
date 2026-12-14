import OCREngine
import XCTest

final class OCREngineTests: XCTestCase {
    func testDefaultLanguages() {
        let service = OCRService()
        XCTAssertTrue(service.preferredLanguages.contains("zh-Hans"))
        XCTAssertTrue(service.preferredLanguages.contains("en-US"))
    }
}
