import CoreGraphics
import Foundation
import ScreenMindCore

public protocol Capturing: Sendable {
    @MainActor func captureAllDisplays() async throws -> [DisplaySnapshot]
    @MainActor func captureFrontmostWindow() async throws -> CapturedImageAsset?
    @MainActor func saveLastRegion(_ region: CaptureRegionDescriptor)
    @MainActor func loadLastRegion() -> CaptureRegionDescriptor?
    @MainActor func updatePinState(activeCount: Int, visible: Bool)
}

/// Coordinates screen capture snapshots, last-region persistence, and Pin state telemetry for Sub-PRD 02 (`CaptureEngine`).
/// Concrete UI overlays and borderless Pin panels live in `ScreenMindApp` while keeping domain logic and rendering here.
@MainActor
public final class CaptureService: Capturing {
    public private(set) var pinsVisible: Bool = true
    public private(set) var activePinCount: Int = 0
    public private(set) var lastRegion: CaptureRegionDescriptor?

    private let userDefaults: UserDefaults
    private let lastRegionKey: String
    private let snapshotter: ScreenSnapshotter

    public init(
        userDefaults: UserDefaults = .standard,
        lastRegionKey: String = "com.screenmind.capture.lastRegion.v1"
    ) {
        self.userDefaults = userDefaults
        self.lastRegionKey = lastRegionKey
        self.snapshotter = ScreenSnapshotter()
        if let data = userDefaults.data(forKey: lastRegionKey) {
            do {
                self.lastRegion = try JSONDecoder().decode(CaptureRegionDescriptor.self, from: data)
            } catch {
                AppLogger.capture.error("Failed to decode persisted lastRegion: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    public func captureAllDisplays() async throws -> [DisplaySnapshot] {
        try await snapshotter.captureAllDisplays()
    }

    public func captureFrontmostWindow() async throws -> CapturedImageAsset? {
        try await snapshotter.captureFrontmostWindow()
    }

    public func saveLastRegion(_ region: CaptureRegionDescriptor) {
        lastRegion = region
        do {
            let encoded = try JSONEncoder().encode(region)
            userDefaults.set(encoded, forKey: lastRegionKey)
        } catch {
            AppLogger.capture.error("Failed to encode lastRegion: \(error.localizedDescription, privacy: .public)")
        }
    }

    public func loadLastRegion() -> CaptureRegionDescriptor? {
        lastRegion
    }

    public func updatePinState(activeCount: Int, visible: Bool) {
        self.activePinCount = max(0, activeCount)
        self.pinsVisible = visible
    }
}
