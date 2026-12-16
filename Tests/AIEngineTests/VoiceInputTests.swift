import AIEngine
import Foundation
import ScreenMindCore
import Testing

private final class MockWhisperURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@Suite("Voice Input Models, Silence Auto-Stop & Whisper Client", .serialized)
struct VoiceInputTests {
    @Test("VoiceTextMerger appends spoken text cleanly onto existing CJK and Latin drafts")
    func mergesSpokenTextWithExistingDraft() {
        #expect(VoiceTextMerger.merge(existingDraft: "", spokenText: "帮我总结这段代码") == "帮我总结这段代码")
        #expect(VoiceTextMerger.merge(existingDraft: "请解释一下", spokenText: "这个报错原因") == "请解释一下这个报错原因")
        #expect(VoiceTextMerger.merge(existingDraft: "Explain this", spokenText: "error message") == "Explain this error message")
        #expect(VoiceTextMerger.merge(existingDraft: "Trailing space ", spokenText: "keeps single gap") == "Trailing space keeps single gap")
        #expect(VoiceTextMerger.merge(existingDraft: "保持原稿", spokenText: "   ") == "保持原稿")
    }

    @Test("SilenceAutoStopTracker only triggers after speech activity and configured silence window")
    func silenceAutoStopStateMachine() {
        var tracker = SilenceAutoStopTracker(silenceTimeoutSeconds: 2.0, speechThreshold: 0.05)

        // Silence before any speech should never prematurely stop
        #expect(tracker.recordSample(level: 0.01, timestamp: 1.0) == false)
        #expect(tracker.recordSample(level: 0.01, timestamp: 5.0) == false)
        #expect(tracker.hasDetectedSpeech == false)

        // User starts speaking
        #expect(tracker.recordSample(level: 0.25, timestamp: 6.0) == false)
        #expect(tracker.hasDetectedSpeech == true)

        // Short pause under timeout
        #expect(tracker.recordSample(level: 0.01, timestamp: 7.5) == false)

        // Speaks again -> resets timer
        #expect(tracker.recordSample(level: 0.18, timestamp: 7.8) == false)
        #expect(tracker.recordSample(level: 0.01, timestamp: 9.0) == false)

        // Exceeds 2.0s silence window -> triggers auto-stop
        #expect(tracker.recordSample(level: 0.01, timestamp: 9.85) == true)

        // Timeout == 0 disables auto-stop completely
        var disabled = SilenceAutoStopTracker(silenceTimeoutSeconds: 0)
        #expect(disabled.recordSample(level: 0.3, timestamp: 1.0) == false)
        #expect(disabled.recordSample(level: 0.0, timestamp: 100.0) == false)
    }

    @Test("WhisperTranscriptionClient resolves base URLs and builds valid multipart payloads")
    func resolvesWhisperEndpointAndBuildsMultipart() throws {
        #expect(
            try WhisperTranscriptionClient.resolveEndpointURL(baseURL: "https://api.openai.com/v1").absoluteString
                == "https://api.openai.com/v1/audio/transcriptions"
        )
        #expect(
            try WhisperTranscriptionClient.resolveEndpointURL(baseURL: "http://127.0.0.1:8000/v1/").absoluteString
                == "http://127.0.0.1:8000/v1/audio/transcriptions"
        )
        #expect(
            try WhisperTranscriptionClient.resolveEndpointURL(baseURL: "https://api.openai.com").absoluteString
                == "https://api.openai.com/v1/audio/transcriptions"
        )
        #expect(
            try WhisperTranscriptionClient.resolveEndpointURL(baseURL: "https://api.groq.com/openai/v1/audio/transcriptions").absoluteString
                == "https://api.groq.com/openai/v1/audio/transcriptions"
        )

        let body = WhisperTranscriptionClient.buildMultipartBody(
            boundary: "TEST-BOUNDARY",
            audioData: Data([0x52, 0x49, 0x46, 0x46]),
            filename: "voice.wav",
            mimeType: "audio/wav",
            model: "whisper-1",
            languageCode: "zh"
        )
        let text = String(decoding: body, as: UTF8.self)
        #expect(text.contains("name=\"model\"\r\n\r\nwhisper-1"))
        #expect(text.contains("name=\"language\"\r\n\r\nzh"))
        #expect(text.contains("filename=\"voice.wav\""))
        #expect(text.contains("--TEST-BOUNDARY--"))
    }

    @Test("WhisperTranscriptionClient uploads audio, parses JSON text, and surfaces HTTP errors")
    func uploadsAndParsesWhisperResponse() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockWhisperURLProtocol.self]
        let client = WhisperTranscriptionClient(session: URLSession(configuration: config))

        let tempWAV = FileManager.default.temporaryDirectory.appendingPathComponent("test-voice-\(UUID().uuidString).wav")
        try Data("RIFF0000WAVE".utf8).write(to: tempWAV)
        defer { try? FileManager.default.removeItem(at: tempWAV) }

        MockWhisperURLProtocol.handler = { req in
            #expect(req.httpMethod == "POST")
            #expect(req.url?.absoluteString == "https://api.openai.com/v1/audio/transcriptions")
            #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer sk-voice-test")
            #expect(req.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data("{\"text\":\"  帮我用中文解释这段代码  \"}".utf8))
        }

        let transcript = try await client.transcribe(
            audioFileURL: tempWAV,
            baseURL: "https://api.openai.com/v1",
            model: "whisper-1",
            apiKey: "sk-voice-test",
            languageCode: "zh"
        )
        #expect(transcript == "帮我用中文解释这段代码")

        // Verify HTTP error extraction
        MockWhisperURLProtocol.handler = { req in
            let resp = HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (resp, Data("{\"error\":{\"message\":\"Invalid API key\"}}".utf8))
        }

        await #expect(throws: ScreenMindError.self) {
            _ = try await client.transcribe(
                audioFileURL: tempWAV,
                baseURL: "https://api.openai.com/v1",
                model: "whisper-1",
                apiKey: "bad-key",
                languageCode: nil
            )
        }
    }

    @Test("VoiceInputLocaleOption maps locale IDs to Whisper ISO-639-1 hints cleanly")
    func mapsLocaleIDsToWhisperHints() {
        #expect(VoiceInputLocaleOption.whisperLanguageCode(for: "zh-CN") == "zh")
        #expect(VoiceInputLocaleOption.whisperLanguageCode(for: "en-US") == "en")
        #expect(VoiceInputLocaleOption.whisperLanguageCode(for: "ja-JP") == "ja")
        #expect(VoiceInputLocaleOption.whisperLanguageCode(for: "auto") == nil)
    }
}
