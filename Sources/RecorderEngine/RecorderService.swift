import CoreGraphics
import Foundation
import ScreenMindCore

/// High-leverage facade actor for Sub-PRD 05 (`RecorderEngine`).
/// Ticket 02 fills in live `ScreenCaptureRecorder` capture and Ticket 03 fills in `ClipExporter` / `GIFEncoder`.
public actor RecorderService: RecordingManaging {
    public private(set) var state: RecordingSessionState = .idle
    private var telemetrySubscribers: [UUID: AsyncStream<RecordingTelemetry>.Continuation] = [:]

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

    public func startRecording(options: RecordingOptions) async throws {
        state = .recording
        AppLogger.recorder.info("RecorderService startRecording(fps=\(options.framesPerSecond))")
    }

    public func pauseRecording() async {
        guard state == .recording else { return }
        state = .paused
    }

    public func resumeRecording() async {
        guard state == .paused else { return }
        state = .recording
    }

    public func stopRecording() async throws -> RecordedClipInfo? {
        state = .idle
        return nil
    }

    public func exportClip(
        request: ClipExportRequest,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> ClipExportResult {
        onProgress?(1.0)
        throw ScreenMindError.unsupportedOperation("Exporter pending Ticket 03")
    }

    public func extractFrame(
        from sourceURL: URL,
        atSeconds seconds: Double,
        beautify: FrameBeautifyOptions? = nil
    ) async throws -> CGImage {
        throw ScreenMindError.unsupportedOperation("Frame extractor pending Ticket 03")
    }

    public func trashExportedFile(at url: URL) async throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
    }

    public func discardCurrentRecording() async {
        state = .idle
    }
}
