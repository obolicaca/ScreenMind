import CoreGraphics
import Foundation
import ScreenMindCore

/// High-leverage facade actor for Sub-PRD 05 (`RecorderEngine`).
/// Coordinates live `ScreenCaptureRecorder` capture, zero-drift pause/resume, telemetry streaming,
/// multi-segment hardware export (`ClipExporter` / `GIFEncoder`), frame extraction, and safe Trash deletion.
public actor RecorderService: RecordingManaging {
    public private(set) var state: RecordingSessionState = .idle
    private var activeRecorder: ScreenCaptureRecorder?
    private var telemetrySubscribers: [UUID: AsyncStream<RecordingTelemetry>.Continuation] = [:]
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

    private func removeSubscriber(_ id: UUID) {
        telemetrySubscribers.removeValue(forKey: id)
    }

    private func broadcastTelemetry(_ telemetry: RecordingTelemetry) {
        for continuation in telemetrySubscribers.values {
            continuation.yield(telemetry)
        }
    }

    private func recordStreamError(_ error: Error) {
        lastStreamErrorMessage = error.localizedDescription
    }

    public func startRecording(options: RecordingOptions) async throws {
        if state != .idle {
            await discardCurrentRecording()
        }

        state = .preparing
        lastStreamErrorMessage = nil

        let recorder = ScreenCaptureRecorder(
            options: options,
            onTelemetry: { [weak self] telemetry in
                Task { await self?.broadcastTelemetry(telemetry) }
            },
            onStreamError: { [weak self] error in
                Task { await self?.recordStreamError(error) }
            }
        )

        do {
            try await recorder.start()
            activeRecorder = recorder
            state = .recording
        } catch {
            state = .idle
            activeRecorder = nil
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
        let recorder = activeRecorder
        activeRecorder = nil
        state = .idle
        if let recorder {
            await recorder.discard()
        }
    }
}
