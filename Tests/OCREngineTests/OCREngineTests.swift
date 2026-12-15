import OCREngine
import Testing

@Suite("OCREngine Baseline")
struct OCREngineTests {
    @Test("Default OCR languages include Simplified Chinese and English")
    func defaultLanguages() {
        let service = OCRService()
        #expect(service.preferredLanguages.contains("zh-Hans"))
        #expect(service.preferredLanguages.contains("en-US"))
    }
}
