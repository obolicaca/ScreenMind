import AVFoundation
import Foundation
import ScreenMindCore
import Speech

/// Synchronous one-shot buffer feeder for `AVAudioConverter.convert` satisfying Swift 6 `@Sendable` checks cleanly.
private final class OneShotPCMBufferFeeder: @unchecked Sendable {
    private let buffer: AVAudioPCMBuffer
    private var didProvide = false

    init(buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }

    func nextBuffer(outStatus: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
        if didProvide {
            outStatus.pointee = .noDataNow
            return nil
        }
        didProvide = true
        outStatus.pointee = .haveData
        return buffer
    }
}

/// Thread-safe bridge isolating real-time `AVAudioEngine` tap writes from `@MainActor` UI state.
private final class AudioTapCaptureBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var speechRequest: SFSpeechAudioBufferRecognitionRequest?
    private var wavFile: AVAudioFile?
    private var converter: AVAudioConverter?
    private var targetFormat: AVAudioFormat?
    private var lastLevelDispatchUptime: TimeInterval = 0

    func configureForAppleSpeech(_ request: SFSpeechAudioBufferRecognitionRequest) {
        lock.lock()
        defer { lock.unlock() }
        self.speechRequest = request
        self.wavFile = nil
        self.converter = nil
        self.targetFormat = nil
    }

    func configureForWAVRecording(outputURL: URL, inputFormat: AVAudioFormat) throws {
        guard let pcm16k = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16_000,
            channels: 1,
            interleaved: true
        ) else {
            throw ScreenMindError.voiceInputFailed("无法初始化 16kHz 音频格式。")
        }

        let file = try AVAudioFile(
            forWriting: outputURL,
            settings: pcm16k.settings,
            commonFormat: .pcmFormatInt16,
            interleaved: true
        )
        let conv = AVAudioConverter(from: inputFormat, to: pcm16k)

        lock.lock()
        defer { lock.unlock() }
        self.speechRequest = nil
        self.wavFile = file
        self.converter = conv
        self.targetFormat = pcm16k
    }

    func process(buffer: AVAudioPCMBuffer) -> Float? {
        let level = VoiceAudioDeviceManager.normalizedAudioLevel(from: buffer)

        lock.lock()
        let request = self.speechRequest
        let file = self.wavFile
        let conv = self.converter
        let targetFmt = self.targetFormat
        let now = ProcessInfo.processInfo.systemUptime
        let shouldEmitLevel = (now - lastLevelDispatchUptime) >= 0.065
        if shouldEmitLevel {
            lastLevelDispatchUptime = now
        }
        lock.unlock()

        if let request {
            request.append(buffer)
        } else if let file, let conv, let targetFmt {
            let ratio = targetFmt.sampleRate / max(1.0, buffer.format.sampleRate)
            let capacity = max(256, AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64)
            if let converted = AVAudioPCMBuffer(pcmFormat: targetFmt, frameCapacity: capacity) {
                let feeder = OneShotPCMBufferFeeder(buffer: buffer)
                var error: NSError?
                conv.convert(to: converted, error: &error) { _, outStatus in
                    feeder.nextBuffer(outStatus: outStatus)
                }
                if error == nil, converted.frameLength > 0 {
                    try? file.write(from: converted)
                }
            }
        }

        return shouldEmitLevel ? level : nil
    }

    func makeTapBlock(onLevel: @escaping @Sendable (Float) -> Void) -> AVAudioNodeTapBlock {
        return { [self] buffer, _ in
            guard let level = self.process(buffer: buffer) else { return }
            onLevel(level)
        }
    }

    func finish() {
        lock.lock()
        let request = speechRequest
        speechRequest = nil
        wavFile = nil
        converter = nil
        targetFormat = nil
        lock.unlock()
        request?.endAudio()
    }
}

/// Nonisolated Speech callback helpers ensuring Swift 6 never injects `@MainActor` isolation checks
/// onto closures invoked by Apple Speech framework background queues.
public enum VoiceSpeechCallbackFactory {
    public static func makeResultHandler(
        onEvent: @escaping @Sendable (_ transcript: String?, _ isFinal: Bool, _ errorText: String?) -> Void
    ) -> (SFSpeechRecognitionResult?, (any Error)?) -> Void {
        return { result, error in
            let transcript = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let errorText = error?.localizedDescription
            onEvent(transcript, isFinal, errorText)
        }
    }

    public static func requestAuthorization() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status == .authorized)
                }
            }
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }
}

/// Thread-safe holder so `@MainActor` `VoiceInputSession.deinit` can reliably tear down
/// timers, tasks, `AVAudioEngine`, and temp WAV files under Swift 6 strict concurrency.
private final class VoiceSessionCleanupBox: @unchecked Sendable {
    private let lock = NSLock()
    var audioEngine: AVAudioEngine?
    var tapBridge: AudioTapCaptureBridge?
    var recognitionTask: SFSpeechRecognitionTask?
    var startTask: Task<Void, Never>?
    var whisperUploadTask: Task<Void, Never>?
    var finalizeGraceTask: Task<Void, Never>?
    var elapsedTimer: Timer?
    var tempWAVURL: URL?

    func withLock<T>(_ body: (VoiceSessionCleanupBox) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(self)
    }

    func cleanupForDeinit() {
        lock.lock()
        let engine = audioEngine; audioEngine = nil
        let bridge = tapBridge; tapBridge = nil
        let recTask = recognitionTask; recognitionTask = nil
        let sTask = startTask; startTask = nil
        let uploadTask = whisperUploadTask; whisperUploadTask = nil
        let graceTask = finalizeGraceTask; finalizeGraceTask = nil
        let timer = elapsedTimer; elapsedTimer = nil
        let wavURL = tempWAVURL; tempWAVURL = nil
        lock.unlock()

        sTask?.cancel()
        graceTask?.cancel()
        uploadTask?.cancel()
        recTask?.cancel()
        bridge?.finish()
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        if let timer {
            if Thread.isMainThread {
                timer.invalidate()
            } else {
                DispatchQueue.main.async { timer.invalidate() }
            }
        }
        if let wavURL {
            try? FileManager.default.removeItem(at: wavURL)
        }
    }
}

/// Interactive dual-engine voice dictation session (`Apple Speech` live streaming + `Whisper` HTTP transcription).
/// Designed for reuse across both the Split OCR/AI composer and the `⌥⌘A` Active Window AI floating card.
@MainActor
public final class VoiceInputSession: ObservableObject {
    @Published public private(set) var state: VoiceInputState = .idle
    @Published public private(set) var audioLevel: Float = 0
    @Published public private(set) var elapsedSeconds: TimeInterval = 0
    @Published public private(set) var liveTranscript: String = ""
    @Published public private(set) var activeEngine: VoiceInputEngineKind = .appleSpeech
    @Published public private(set) var errorPermissionKind: SystemPermissionKind?

    private let whisperClient: WhisperTranscriptionClient
    private let cleanupBox = VoiceSessionCleanupBox()
    private var audioEngine: AVAudioEngine? {
        didSet { cleanupBox.withLock { $0.audioEngine = audioEngine } }
    }
    private var tapBridge: AudioTapCaptureBridge? {
        didSet { cleanupBox.withLock { $0.tapBridge = tapBridge } }
    }
    private var recognitionTask: SFSpeechRecognitionTask? {
        didSet { cleanupBox.withLock { $0.recognitionTask = recognitionTask } }
    }
    private var startTask: Task<Void, Never>? {
        didSet { cleanupBox.withLock { $0.startTask = startTask } }
    }
    private var whisperUploadTask: Task<Void, Never>? {
        didSet { cleanupBox.withLock { $0.whisperUploadTask = whisperUploadTask } }
    }
    private var finalizeGraceTask: Task<Void, Never>? {
        didSet { cleanupBox.withLock { $0.finalizeGraceTask = finalizeGraceTask } }
    }
    private var elapsedTimer: Timer? {
        didSet { cleanupBox.withLock { $0.elapsedTimer = elapsedTimer } }
    }
    private var tempWAVURL: URL? {
        didSet { cleanupBox.withLock { $0.tempWAVURL = tempWAVURL } }
    }

    private var activeConfig: VoiceTranscriptionConfig?
    private var baseDraftSnapshot: String = ""
    private var silenceTracker = SilenceAutoStopTracker(silenceTimeoutSeconds: 2.5)
    private var generation: UInt64 = 0
    private var hasCommittedCurrentSession = false

    private var onDraftUpdate: ((String) -> Void)?
    private var onFinalCommit: ((String, Bool) -> Void)?
    private var onCancelRestore: ((String) -> Void)?

    public init(whisperClient: WhisperTranscriptionClient = WhisperTranscriptionClient()) {
        self.whisperClient = whisperClient
    }

    deinit {
        cleanupBox.cleanupForDeinit()
    }

    /// Toggles voice dictation: starts listening when idle/error, stops and finalizes when listening.
    public func toggle(
        existingDraft: String,
        config: VoiceTranscriptionConfig,
        onDraftUpdate: @escaping (String) -> Void,
        onFinalCommit: @escaping (_ mergedText: String, _ shouldAutoSend: Bool) -> Void,
        onCancelRestore: @escaping (String) -> Void
    ) {
        switch state {
        case .listening:
            stopAndFinalize()
        case .requestingPermission, .transcribing:
            cancel()
        case .idle, .error:
            if startTask != nil {
                cancel()
                return
            }
            self.baseDraftSnapshot = existingDraft
            self.onDraftUpdate = onDraftUpdate
            self.onFinalCommit = onFinalCommit
            self.onCancelRestore = onCancelRestore
            state = .requestingPermission
            startTask = Task { [weak self] in
                await self?.start(
                    existingDraft: existingDraft,
                    config: config,
                    onDraftUpdate: onDraftUpdate,
                    onFinalCommit: onFinalCommit,
                    onCancelRestore: onCancelRestore
                )
            }
        }
    }

    public func start(
        existingDraft: String,
        config: VoiceTranscriptionConfig,
        onDraftUpdate: @escaping (String) -> Void,
        onFinalCommit: @escaping (_ mergedText: String, _ shouldAutoSend: Bool) -> Void,
        onCancelRestore: @escaping (String) -> Void
    ) async {
        guard !Task.isCancelled else {
            startTask = nil
            return
        }
        teardownRuntime(deleteTempFile: true, cancelPendingStart: false)
        generation &+= 1
        let runGen = generation

        self.activeConfig = config
        self.activeEngine = config.engine
        self.baseDraftSnapshot = existingDraft
        self.liveTranscript = ""
        self.audioLevel = 0
        self.elapsedSeconds = 0
        self.errorPermissionKind = nil
        self.hasCommittedCurrentSession = false
        self.silenceTracker = SilenceAutoStopTracker(silenceTimeoutSeconds: config.autoStopSilenceSeconds)
        self.onDraftUpdate = onDraftUpdate
        self.onFinalCommit = onFinalCommit
        self.onCancelRestore = onCancelRestore

        state = .requestingPermission

        // 1. Microphone permission (required for both engines)
        let micGranted = await requestMicrophoneAuthorization()
        guard runGen == generation, !Task.isCancelled else {
            if runGen == generation { startTask = nil }
            return
        }
        guard micGranted else {
            startTask = nil
            fail(with: ScreenMindError.permissionDenied(.microphone).localizedDescription, permission: .microphone)
            return
        }

        // 2. Engine-specific startup
        switch config.engine {
        case .appleSpeech:
            let speechGranted = await requestSpeechAuthorization()
            guard runGen == generation, !Task.isCancelled else {
                if runGen == generation { startTask = nil }
                return
            }
            guard speechGranted else {
                startTask = nil
                fail(with: ScreenMindError.permissionDenied(.speechRecognition).localizedDescription, permission: .speechRecognition)
                return
            }
            startTask = nil
            startAppleSpeechPipeline(config: config, runGen: runGen)

        case .openAIWhisper:
            do {
                _ = try WhisperTranscriptionClient.resolveEndpointURL(baseURL: config.whisperBaseURL)
            } catch {
                startTask = nil
                fail(with: error.localizedDescription, permission: nil)
                return
            }
            startTask = nil
            startWhisperRecordingPipeline(config: config, runGen: runGen)
        }
    }

    /// Stops recording cleanly and commits the final transcript (or uploads audio in Whisper mode).
    public func stopAndFinalize() {
        guard state.isListening else { return }
        let runGen = generation
        let config = activeConfig

        stopAudioCaptureOnly()

        switch config?.engine ?? activeEngine {
        case .appleSpeech:
            // Transition immediately to `.transcribing` to block duplicate stopAndFinalize() calls,
            // while giving Apple Speech a brief grace window to deliver final punctuated text.
            state = .transcribing
            finalizeGraceTask?.cancel()
            finalizeGraceTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(320))
                guard let self, !Task.isCancelled, self.generation == runGen, !self.hasCommittedCurrentSession else { return }
                self.finalizeGraceTask = nil
                self.recognitionTask?.cancel()
                self.recognitionTask = nil
                self.commitFinalTranscript(self.liveTranscript)
            }

        case .openAIWhisper:
            guard let wavURL = tempWAVURL, let config else {
                fail(with: "未找到录音缓存文件，请重试。", permission: nil)
                return
            }
            state = .transcribing
            whisperUploadTask = Task { @MainActor [weak self] in
                guard let self else { return }
                defer {
                    try? FileManager.default.removeItem(at: wavURL)
                    if self.tempWAVURL == wavURL { self.tempWAVURL = nil }
                }
                do {
                    let languageCode = VoiceInputLocaleOption.whisperLanguageCode(for: config.localeID)
                    let text = try await self.whisperClient.transcribe(
                        audioFileURL: wavURL,
                        baseURL: config.whisperBaseURL,
                        model: config.whisperModelName,
                        apiKey: config.whisperAPIKey,
                        languageCode: languageCode
                    )
                    guard self.generation == runGen else { return }
                    self.commitFinalTranscript(text)
                } catch is CancellationError {
                    return
                } catch {
                    guard self.generation == runGen else { return }
                    self.fail(with: error.localizedDescription, permission: nil)
                }
            }
        }
    }

    /// Aborts active recording/transcription and restores the pre-recording composer draft.
    public func cancel() {
        let shouldRestore = state.isBusy
        let snapshot = baseDraftSnapshot
        let restoreCallback = onCancelRestore
        generation &+= 1
        teardownRuntime(deleteTempFile: true)
        onDraftUpdate = nil
        onFinalCommit = nil
        onCancelRestore = nil
        state = .idle
        audioLevel = 0
        elapsedSeconds = 0
        liveTranscript = ""
        errorPermissionKind = nil
        if shouldRestore {
            restoreCallback?(snapshot)
        }
    }

    /// Stops any active recording/transcription without restoring the pre-recording draft
    /// (used when the user manually submits the current live text before silence auto-stop).
    public func stopSilentlyWithoutRestoring() {
        guard state.isBusy else { return }
        generation &+= 1
        hasCommittedCurrentSession = true
        teardownRuntime(deleteTempFile: true)
        onDraftUpdate = nil
        onFinalCommit = nil
        onCancelRestore = nil
        state = .idle
        audioLevel = 0
        elapsedSeconds = 0
        liveTranscript = ""
        errorPermissionKind = nil
    }

    public func clearError() {
        if case .error = state {
            state = .idle
            errorPermissionKind = nil
        }
    }

    // MARK: - Apple Speech Live Pipeline

    private func startAppleSpeechPipeline(config: VoiceTranscriptionConfig, runGen: UInt64) {
        let locale: Locale
        if config.localeID == "auto" || config.localeID.isEmpty {
            locale = Locale.current
        } else {
            locale = Locale(identifier: config.localeID)
        }

        guard let recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer() else {
            fail(with: "当前系统不支持所选语种（\(config.localeID)）的 Apple 语音识别。", permission: nil)
            return
        }
        guard recognizer.isAvailable else {
            fail(with: "Apple 语音识别服务暂不可用，请检查网络或在设置中切换为 Whisper 模式。", permission: nil)
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        if config.preferOnDevice && recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        let engine = AVAudioEngine()
        VoiceAudioDeviceManager.applyPreferredInputDevice(uid: config.preferredMicrophoneUID, to: engine)

        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            fail(with: "麦克风输入格式不可用，请在「偏好设置 → 语音输入」检查输入设备。", permission: nil)
            return
        }

        let bridge = AudioTapCaptureBridge()
        bridge.configureForAppleSpeech(request)
        self.tapBridge = bridge

        let tapBlock = bridge.makeTapBlock { [weak self] level in
            Task { @MainActor [weak self] in
                self?.handleAudioLevelSample(level, runGen: runGen)
            }
        }
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat, block: tapBlock)

        do {
            engine.prepare()
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            self.tapBridge?.finish()
            self.tapBridge = nil
            fail(with: "无法启动麦克风采集：\(error.localizedDescription)", permission: nil)
            return
        }

        self.audioEngine = engine
        beginListeningTimer(runGen: runGen)

        let resultHandler = VoiceSpeechCallbackFactory.makeResultHandler { [weak self] transcript, isFinal, errorText in
            Task { @MainActor [weak self] in
                guard let self, self.generation == runGen else { return }

                if let transcript, !transcript.isEmpty {
                    self.liveTranscript = transcript
                    self.silenceTracker.markSpeechActivity(timestamp: ProcessInfo.processInfo.systemUptime)
                    let merged = VoiceTextMerger.merge(existingDraft: self.baseDraftSnapshot, spokenText: transcript)
                    self.onDraftUpdate?(merged)
                }

                if isFinal {
                    self.stopAudioCaptureOnly()
                    self.recognitionTask = nil
                    self.commitFinalTranscript(transcript ?? self.liveTranscript)
                    return
                }

                if let errorText, !self.hasCommittedCurrentSession {
                    // When user stopped manually, Apple Speech may emit a benign cancellation/no-speech error;
                    // preserve any already recognized transcript cleanly.
                    if !self.liveTranscript.isEmpty {
                        self.stopAudioCaptureOnly()
                        self.recognitionTask = nil
                        self.commitFinalTranscript(self.liveTranscript)
                    } else if self.state.isListening {
                        self.fail(with: "语音识别中断：\(errorText)", permission: nil)
                    }
                }
            }
        }
        self.recognitionTask = recognizer.recognitionTask(with: request, resultHandler: resultHandler)
    }

    // MARK: - Whisper WAV Recording Pipeline

    private func startWhisperRecordingPipeline(config: VoiceTranscriptionConfig, runGen: UInt64) {
        let wavURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("screenmind-voice-\(UUID().uuidString).wav")

        let engine = AVAudioEngine()
        VoiceAudioDeviceManager.applyPreferredInputDevice(uid: config.preferredMicrophoneUID, to: engine)

        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            fail(with: "麦克风输入格式不可用，请在「偏好设置 → 语音输入」检查输入设备。", permission: nil)
            return
        }

        let bridge = AudioTapCaptureBridge()
        do {
            try bridge.configureForWAVRecording(outputURL: wavURL, inputFormat: inputFormat)
        } catch {
            fail(with: "创建录音缓存失败：\(error.localizedDescription)", permission: nil)
            return
        }

        self.tapBridge = bridge
        self.tempWAVURL = wavURL

        let tapBlock = bridge.makeTapBlock { [weak self] level in
            Task { @MainActor [weak self] in
                self?.handleAudioLevelSample(level, runGen: runGen)
            }
        }
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat, block: tapBlock)

        do {
            engine.prepare()
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            self.tapBridge?.finish()
            self.tapBridge = nil
            try? FileManager.default.removeItem(at: wavURL)
            self.tempWAVURL = nil
            fail(with: "无法启动麦克风录音：\(error.localizedDescription)", permission: nil)
            return
        }

        self.audioEngine = engine
        beginListeningTimer(runGen: runGen)
    }

    // MARK: - Helpers

    private func beginListeningTimer(runGen: UInt64) {
        let startDate = Date()
        state = .listening(startedAt: startDate)
        elapsedSeconds = 0
        elapsedTimer?.invalidate()
        elapsedTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.generation == runGen, case let .listening(startedAt) = self.state else { return }
                self.elapsedSeconds = Date().timeIntervalSince(startedAt)
            }
        }
    }

    private func handleAudioLevelSample(_ sampleLevel: Float, runGen: UInt64) {
        guard generation == runGen, state.isListening else { return }
        audioLevel = audioLevel * 0.42 + sampleLevel * 0.58

        if silenceTracker.recordSample(level: sampleLevel, timestamp: ProcessInfo.processInfo.systemUptime) {
            AppLogger.ai.info("Voice input auto-stopped after silence timeout")
            stopAndFinalize()
        }
    }

    private func commitFinalTranscript(_ text: String) {
        guard !hasCommittedCurrentSession else { return }
        hasCommittedCurrentSession = true

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let shouldAutoSend = (activeConfig?.autoSendAfterRecognition ?? false) && !trimmed.isEmpty
        let merged = VoiceTextMerger.merge(existingDraft: baseDraftSnapshot, spokenText: trimmed)

        teardownRuntime(deleteTempFile: true)
        state = .idle
        audioLevel = 0
        elapsedSeconds = 0
        liveTranscript = ""

        if !trimmed.isEmpty {
            onFinalCommit?(merged, shouldAutoSend)
        } else {
            onCancelRestore?(baseDraftSnapshot)
        }
    }

    private func fail(with message: String, permission: SystemPermissionKind?) {
        AppLogger.ai.error("Voice input failed: \(message, privacy: .public)")
        teardownRuntime(deleteTempFile: true)
        audioLevel = 0
        elapsedSeconds = 0
        errorPermissionKind = permission
        state = .error(message)
    }

    private func stopAudioCaptureOnly() {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            audioEngine = nil
        }
        tapBridge?.finish()
        tapBridge = nil
        audioLevel = 0
    }

    private func teardownRuntime(deleteTempFile: Bool, cancelPendingStart: Bool = true) {
        stopAudioCaptureOnly()
        if cancelPendingStart {
            startTask?.cancel()
            startTask = nil
        }
        finalizeGraceTask?.cancel()
        finalizeGraceTask = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        whisperUploadTask?.cancel()
        whisperUploadTask = nil
        if deleteTempFile, let wavURL = tempWAVURL {
            try? FileManager.default.removeItem(at: wavURL)
            tempWAVURL = nil
        }
    }

    private func requestMicrophoneAuthorization() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    private func requestSpeechAuthorization() async -> Bool {
        await VoiceSpeechCallbackFactory.requestAuthorization()
    }
}
