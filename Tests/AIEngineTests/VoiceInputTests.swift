import AIEngine
import AVFoundation
import Foundation
import ScreenMindCore
import Speech
import Testing

private final class MockWhisperURLProtocol: URLProtocol {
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

    @Test("Audio tap and Speech result callbacks run safely on background queues without Swift 6 @MainActor assertion traps")
    func backgroundQueueCallbacksDoNotTrapMainActorIsolation() async {
        // Construct callbacks from a @MainActor context, then execute them on a background DispatchQueue
        // mirroring AVFAudio's RealtimeMessenger.mServiceQueue.
        let levelBox = LockedValue<Float?>(nil)
        let speechBox = LockedValue<String?>(nil)

        let holder = await MainActor.run { () -> ObjCCallbackHolder in
            let tap = VoiceAudioTapFactory.makeLevelTapBlock { lvl in
                levelBox.set(lvl)
            }
            let rawSpeech = VoiceSpeechCallbackFactory.makeResultHandler { _, _, errText in
                speechBox.set(errText)
            }
            return ObjCCallbackHolder(tap: tap, speech: rawSpeech)
        }

        await withCheckedContinuation { continuation in
            DispatchQueue(label: "test.realtime.messenger.queue").async {
                let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 256)!
                buffer.frameLength = 256
                if let channel = buffer.floatChannelData?[0] {
                    for i in 0..<256 {
                        channel[i] = 0.25 * sinf(Float(i) * 0.2)
                    }
                }
                let time = AVAudioTime(sampleTime: 0, atRate: 44_100)
                holder.invoke(buffer: buffer, time: time, error: ScreenMindError.voiceInputFailed("test-bg"))
                continuation.resume()
            }
        }

        let capturedLevel = levelBox.get()
        #expect(capturedLevel != nil && (capturedLevel ?? 0) > 0.1)
        #expect(speechBox.get()?.contains("test-bg") == true)
    }

    @Test("MicrophoneLevelMonitor.toggle() does not self-cancel and stops cleanly if toggled off while permission is pending")
    @MainActor
    func microphoneLevelMonitorToggleDoesNotSelfCancel() async {
        // Case 1: Denied permission must actually run and report error (proves toggle() did not self-cancel its startTask).
        let callCount = LockedValue<Int>(0)
        let deniedMonitor = MicrophoneLevelMonitor {
            callCount.set(callCount.get() + 1)
            return false
        }
        deniedMonitor.toggle(preferredDeviceUID: nil)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(callCount.get() == 1)
        #expect(deniedMonitor.isMonitoring == false)
        #expect(deniedMonitor.errorMessage != nil)
        #expect(deniedMonitor.isStarting == false)

        // Case 2: Toggling OFF while permission prompt is suspended cancels startup cleanly without leaking or setting error.
        let pendingMonitor = MicrophoneLevelMonitor {
            try? await Task.sleep(for: .milliseconds(120))
            return false
        }
        pendingMonitor.toggle(preferredDeviceUID: nil)
        #expect(pendingMonitor.isStarting == true)
        pendingMonitor.toggle(preferredDeviceUID: nil)
        #expect(pendingMonitor.isStarting == false)
        try? await Task.sleep(for: .milliseconds(160))
        #expect(pendingMonitor.isMonitoring == false)
        #expect(pendingMonitor.errorMessage == nil)
    }

    @Test("VoiceInputSession.toggle() followed immediately by cancel() aborts pending start and restores the latest draft")
    @MainActor
    func voiceInputSessionImmediateCancelAfterToggleRestoresLatestDraft() async {
        let session = VoiceInputSession()
        var restoredDraft: String?
        let config = VoiceTranscriptionConfig(
            engine: .openAIWhisper,
            localeID: "zh-CN",
            preferOnDevice: true,
            autoSendAfterRecognition: false,
            autoStopSilenceSeconds: 2.5,
            preferredMicrophoneUID: nil,
            whisperBaseURL: "https://api.openai.com/v1",
            whisperModelName: "whisper-1",
            whisperAPIKey: nil
        )

        session.toggle(
            existingDraft: "fresh draft text",
            config: config,
            onDraftUpdate: { _ in },
            onFinalCommit: { _, _ in },
            onCancelRestore: { restoredDraft = $0 }
        )
        #expect(session.state == .requestingPermission)

        session.cancel()
        #expect(session.state == .idle)
        #expect(restoredDraft == "fresh draft text")

        // Ensure cancelled startTask does not re-enter requestingPermission or listening after yielding
        try? await Task.sleep(for: .milliseconds(40))
        #expect(session.state == .idle)
    }

    @Test("VoiceTranscriptionConfig.resolve skips Keychain for offline Apple Speech and reads only for OpenAI Whisper")
    func voiceConfigSkipsKeychainForOfflineAppleSpeech() throws {
        let testService = "com.screenmind.test.voice.\(UUID().uuidString)"
        let keychain = KeychainStore(service: testService)
        let key = SecretKey.aiProviderAPIKey(providerID: "openAICompatible")
        try keychain.save("sk-voice-test-secret", for: key)
        defer { try? keychain.delete(for: key) }

        var settings = AppSettings()
        settings.defaultAIProviderID = "openAICompatible"
        settings.voiceWhisperReuseAIProvider = true

        settings.voiceInputEngine = .appleSpeech
        let offlineConfig = VoiceTranscriptionConfig.resolve(settings: settings, keychain: keychain)
        #expect(offlineConfig.whisperAPIKey == nil)

        settings.voiceInputEngine = .openAIWhisper
        let cloudConfig = VoiceTranscriptionConfig.resolve(settings: settings, keychain: keychain)
        #expect(cloudConfig.whisperAPIKey == "sk-voice-test-secret")
    }
}

private final class ObjCCallbackHolder: @unchecked Sendable {
    private let tap: AVAudioNodeTapBlock
    private let speech: (SFSpeechRecognitionResult?, (any Error)?) -> Void

    init(tap: @escaping AVAudioNodeTapBlock, speech: @escaping (SFSpeechRecognitionResult?, (any Error)?) -> Void) {
        self.tap = tap
        self.speech = speech
    }

    func invoke(buffer: AVAudioPCMBuffer, time: AVAudioTime, error: any Error) {
        tap(buffer, time)
        speech(nil, error)
    }
}

private final class LockedValue<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T

    init(_ initial: T) {
        self.value = initial
    }

    func set(_ newValue: T) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> T {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
