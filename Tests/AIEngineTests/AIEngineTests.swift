import AIEngine
import Testing

@Suite("AIEngine Baseline")
struct AIEngineTests {
    @Test("AI provider kinds and stream chunk defaults match spec")
    func providerKinds() {
        #expect(AIProviderKind.allCases.count == 6)
        #expect(!AIStreamChunk(deltaText: "hello").isFinished)
    }
}
