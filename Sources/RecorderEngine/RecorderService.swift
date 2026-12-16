import CoreGraphics
import Foundation
import ScreenMindCore

/// High-leverage facade actor for Sub-PRD 05 (`RecorderEngine`).
/// Coordinates live `ScreenCaptureRecorder` capture, zero-drift pause/resume, telemetry streaming,
/// multi-segment hardware export (`ClipExporter` / `GIFEncoder`), frame extraction, and safe Trash deletion.
public actor RecorderService: RecordingManaging {
    public private(set) var state: RecordingSessionState = .idle
    private var activeRecorder: ScreenCaptureRecorder?
    private var sessionGeneration: UInt64 = 0
    private var telemetrySubscribers: [UUID: AsyncStream<RecordingTelemetry>.Continuation] = [:]
    private var streamErrorSubscribers: [UUID: AsyncStream<String>.Continuation] = [:]
    private var lastStreamErrorMessage: String?

    public init() {}

    public func currentState() async -> RecordingSessionState {
        state
    }

    public func telemetryStream() async -> AsyncStream<RecordingTelemetry> {
        let id = UUID()
        return AsyncStream { continuation in
            telemetrySubscribers[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeSubscriber(id) }
            }
        }
    }

    /// Emits human-readable error strings if an active capture stream terminates unexpectedly (e.g. display disconnected or macOS revoked sharing).
    public func streamErrorStream() async -> AsyncStream<String> {
        let id = UUID()
        return AsyncStream { continuation in
            streamErrorSubscribers[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeStreamErrorSubscriber(id) }
            }
        }
    }

    private func removeSubscriber(_ id: UUID) {
        telemetrySubscribers.removeValue(forKey: id)
    }

    private func removeStreamErrorSubscriber(_ id: UUID) {
        streamErrorSubscribers.removeValue(forKey: id)
    }

    private func broadcastTelemetry(_ telemetry: RecordingTelemetry) {
        for continuation in telemetrySubscribers.values {
            continuation.yield(telemetry)
        }
    }

    private func handleStreamError(_ error: Error, generation: UInt64) async {
        guard sessionGeneration == generation, state == .recording || state == .paused else { return }
        let message = error.localizedDescription
        lastStreamErrorMessage = message
        let recorder = activeRecorder
        activeRecorder = nil
        state = .idle
        sessionGeneration &+= 1
        if let recorder {
            await recorder.discard()
        }
        for continuation in streamErrorSubscribers.values {
            continuation.yield(message)
        }
    }

    public func startRecording(options: RecordingOptions) async throws {
        if state != .idle {
            await discardCurrentRecording()
        }

        sessionGeneration &+= 1
        let runGen = sessionGeneration
        state = .preparing
        lastStreamErrorMessage = nil

        let recorder = ScreenCaptureRecorder(
            options: options,
            onTelemetry: { [weak self] telemetry in
                Task { await self?.broadcastTelemetry(telemetry) }
            },
            onStreamError: { [weak self] error in
                Task { await self?.handleStreamError(error, generation: runGen) }
            }
        )

        do {
            try await recorder.start()
            guard sessionGeneration == runGen, !Task.isCancelled else {
                await recorder.discard()
                if sessionGeneration == runGen {
                    state = .idle
                    activeRecorder = nil
                }
                throw CancellationError()
            }
            activeRecorder = recorder
            state = .recording
        } catch {
            if sessionGeneration == runGen {
                state = .idle
                activeRecorder = nil
            }
            throw error
        }
    }

    public func pauseRecording() async {
        guard state == .recording, let recorder = activeRecorder else { return }
        state = .paused
        recorder.pause()
    }

    public func resumeRecording() async {
        guard state == .paused, let recorder = activeRecorder else { return }
        state = .recording
        recorder.resume()
    }

    public func stopRecording() async throws -> RecordedClipInfo? {
        guard state.isActive, let recorder = activeRecorder else {
            state = .idle
            return nil
        }
        sessionGeneration &+= 1
        state = .stopping
        activeRecorder = nil
        defer { state = .idle }
        return try await recorder.stop()
    }

    public func exportClip(
        request: ClipExportRequest,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> ClipExportResult {
        switch request.mode {
        case let .gif(gifOptions):
            return try await GIFEncoder.exportGIF(
                request: request,
                options: gifOptions,
                onProgress: onProgress
            )
        case let .video(videoOptions):
            return try await ClipExporter.exportVideo(
                request: request,
                options: videoOptions,
                onProgress: onProgress
            )
        }
    }

    public func extractFrame(
        from sourceURL: URL,
        atSeconds seconds: Double,
        beautify: FrameBeautifyOptions? = nil
    ) async throws -> CGImage {
        try await ClipExporter.extractFrame(
            from: sourceURL,
            atSeconds: seconds,
            beautify: beautify
        )
    }

    public func trashExportedFile(at url: URL) async throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
    }

    public func discardCurrentRecording() async {
        sessionGeneration &+= 1
        let recorder = activeRecorder
        activeRecorder = nil
        state = .idle
        if let recorder {
            await recorder.discard()
        }
    }
}
