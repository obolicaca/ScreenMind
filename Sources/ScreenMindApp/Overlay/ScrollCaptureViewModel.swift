import AppKit
import ApplicationServices
import CaptureEngine
import CoreGraphics
import Foundation
import ScreenMindCore

enum ScrollCapturePhase {
    case capturing
    case completed(CapturedImageAsset)
}

enum ScrollCaptureStatusKind: Equatable {
    case ready(ScrollStitchDirection)
    case paused
    case scrolling
    case autoScrolling
    case tooFast
    case reachedBottom
    case reachedMaxHeight
    case accessibilityNeeded

    func localizedText(language: AppLanguage) -> String {
        switch self {
        case let .ready(dir):
            switch dir {
            case .vertical:
                L10n.text("向下滚动页面", "Scroll down to capture", language: language)
            case .horizontal:
                L10n.text("向左滑动页面", "Scroll horizontally to capture", language: language)
            }
        case .paused:
            L10n.text("已暂停捕获", "Capture paused", language: language)
        case .scrolling:
            L10n.text("正在拼接…", "Stitching…", language: language)
        case .autoScrolling:
            L10n.text("自动滚动中", "Auto-scrolling", language: language)
        case .tooFast:
            L10n.text("滚动过快，请稍慢一点", "Too fast — scroll slower", language: language)
        case .reachedBottom:
            L10n.text("已滚动到底", "Reached end", language: language)
        case .reachedMaxHeight:
            L10n.text("已达最大尺寸，点击完成", "Max size reached", language: language)
        case .accessibilityNeeded:
            L10n.text("需辅助功能权限，可继续手动滚动", "Accessibility needed · Manual scroll active", language: language)
        }
    }
}

enum LongImageStudioInitialTab: Equatable, Sendable {
    case edit
    case split
}

@MainActor
final class ScrollCaptureViewModel: ObservableObject {
    let region: CaptureRegionDescriptor
    let palette: ThemePalette
    let language: AppLanguage
    let defaultSaveDisplayPath: String
    let defaultSaveMode: ExportSaveMode

    @Published var phase: ScrollCapturePhase = .capturing
    @Published var direction: ScrollStitchDirection = .vertical
    @Published var isCaptureEnabled: Bool = true
    @Published var isAutoScrolling: Bool = false
    @Published var statusKind: ScrollCaptureStatusKind = .ready(.vertical)
    @Published var totalWidthPx: Int = 0
    @Published var totalHeightPx: Int = 0
    @Published var frameCount: Int = 0
    @Published var previewImage: NSImage?
    @Published var previewVersion: Int = 0

    var onCompletedAsset: ((CapturedImageAsset) -> Void)?
    var onOpenStudioWithAsset: ((CapturedImageAsset, LongImageStudioInitialTab) -> Void)?
    var onError: ((String) -> Void)?

    private let capturer: LiveRegionCapturer
    private var stitcher: ScrollStitcher
    private var captureLoopTask: Task<Void, Never>?
    private var autoScrollTask: Task<Void, Never>?
    private var consecutiveUnchangedDuringAuto: Int = 0
    private var consecutiveLowConfidence: Int = 0
    private var lastPreviewRenderTime: CFAbsoluteTime = 0
    private var tooFastResetTask: Task<Void, Never>?
    private var isStopped: Bool = false

    init(
        region: CaptureRegionDescriptor,
        palette: ThemePalette,
        language: AppLanguage,
        defaultSaveDisplayPath: String,
        defaultSaveMode: ExportSaveMode
    ) {
        self.region = region
        self.palette = palette
        self.language = language
        self.defaultSaveDisplayPath = defaultSaveDisplayPath
        self.defaultSaveMode = defaultSaveMode
        self.capturer = LiveRegionCapturer(region: region)
        self.stitcher = Self.makeStitcher(direction: .vertical, scale: region.backingScaleFactor)
    }

    private static func makeStitcher(direction: ScrollStitchDirection, scale: CGFloat) -> ScrollStitcher {
        let scrollbarPx = max(18, Int((18.0 * max(1.0, scale)).rounded()))
        return ScrollStitcher(
            config: ScrollStitcherConfig(
                direction: direction,
                scrollbarExclusionPx: scrollbarPx,
                maxHeightPx: 24_000
            )
        )
    }

    var dimensionText: String {
        guard totalWidthPx > 0, totalHeightPx > 0 else {
            let w = Int((region.appKitRect.width * max(1.0, region.backingScaleFactor)).rounded())
            let h = Int((region.appKitRect.height * max(1.0, region.backingScaleFactor)).rounded())
            return "\(w) × \(h) px"
        }
        return "\(totalWidthPx) × \(totalHeightPx) px"
    }

    func setDirection(_ newDirection: ScrollStitchDirection) {
        guard case .capturing = phase, direction != newDirection else { return }
        stopAutoScroll(updateStatus: false)
        direction = newDirection
        stitcher = Self.makeStitcher(direction: newDirection, scale: region.backingScaleFactor)
        totalWidthPx = 0
        totalHeightPx = 0
        frameCount = 0
        previewImage = nil
        statusKind = isCaptureEnabled ? .ready(newDirection) : .paused
    }

    func setCaptureEnabled(_ enabled: Bool) {
        guard case .capturing = phase else { return }
        isCaptureEnabled = enabled
        if !enabled {
            stopAutoScroll(updateStatus: false)
            statusKind = .paused
        } else {
            statusKind = .ready(direction)
        }
    }

    func start() {
        guard captureLoopTask == nil else { return }
        isStopped = false
        captureLoopTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.capturer.prepare()
            } catch {
                self.onError?(error.localizedDescription)
                return
            }

            while !Task.isCancelled && !self.isStopped {
                if self.isCaptureEnabled {
                    do {
                        let cgFrame = try await self.capturer.captureFrame()
                        if Task.isCancelled || self.isStopped { break }
                        if self.isCaptureEnabled {
                            await self.processCapturedFrame(cgFrame)
                        }
                    } catch {
                        if !Task.isCancelled && !self.isStopped {
                            AppLogger.capture.warning("Scroll capture frame skipped: \(error.localizedDescription, privacy: .public)")
                        }
                    }
                }
                // High-frequency ~30 FPS cadence so fast trackpad/wheel scrolls maintain strong overlap without dropping frames
                try? await Task.sleep(nanoseconds: 33_000_000)
            }
        }
    }

    func stopAllLoops() {
        isStopped = true
        stopAutoScroll(updateStatus: false)
        captureLoopTask?.cancel()
        captureLoopTask = nil
        tooFastResetTask?.cancel()
        tooFastResetTask = nil
        capturer.invalidate()
    }

    func toggleAutoScroll() {
        guard case .capturing = phase else { return }
        if isAutoScrolling {
            stopAutoScroll(updateStatus: true)
            return
        }
        if !isCaptureEnabled {
            isCaptureEnabled = true
        }
        guard AXIsProcessTrusted() else {
            statusKind = .accessibilityNeeded
            return
        }
        startAutoScroll()
    }

    func pauseAutoScrollFromUserInteraction() {
        guard isAutoScrolling else { return }
        stopAutoScroll(updateStatus: true)
    }

    func resetCapture() {
        guard case .capturing = phase else { return }
        stopAutoScroll(updateStatus: false)
        stitcher.reset()
        totalWidthPx = 0
        totalHeightPx = 0
        frameCount = 0
        previewImage = nil
        statusKind = isCaptureEnabled ? .ready(direction) : .paused
    }

    func finishCapture(openStudioTab: LongImageStudioInitialTab? = nil) {
        guard case .capturing = phase else { return }
        stopAllLoops()

        let stitcherRef = stitcher
        let scale = max(1.0, region.backingScaleFactor)
        let regionSnapshot = region
        let title = L10n.text("滚动截图", "Scrolling Capture", language: language)

        Task { [weak self] in
            let rendered: CGImage? = await Task.detached(priority: .userInitiated) {
                stitcherRef.renderStitchedImage()
            }.value

            guard let self else { return }
            guard let cgImage = rendered else {
                self.onError?(L10n.text("未捕获到有效画面", "No valid frames captured", language: self.language))
                return
            }
            let logicalSize = CGSize(
                width: CGFloat(cgImage.width) / scale,
                height: CGFloat(cgImage.height) / scale
            )
            let asset = CapturedImageAsset(
                cgImage: cgImage,
                logicalSize: logicalSize,
                backingScaleFactor: scale,
                region: regionSnapshot,
                sourceTitle: title
            )
            self.totalWidthPx = cgImage.width
            self.totalHeightPx = cgImage.height
            self.phase = .completed(asset)

            if let tab = openStudioTab {
                self.onOpenStudioWithAsset?(asset, tab)
            } else {
                self.onCompletedAsset?(asset)
            }
        }
    }

    // MARK: - Private Stitching & Auto-Scroll

    private func processCapturedFrame(_ frame: CGImage) async {
        let stitcherRef = stitcher
        let now = CFAbsoluteTimeGetCurrent()
        let allowPreviewRefresh = (now - lastPreviewRenderTime) >= 0.11
        let lowConfCount = consecutiveLowConfidence

        let result: (ScrollStitchOutcome, Int, Int, Int, CGImage?, Bool) = await Task.detached(priority: .userInitiated) {
            var outcome = stitcherRef.append(frame: frame)
            var didForceRecover = false
            // Never permanently stall if user jumped past a full viewport (e.g. PageDown / scrollbar drag)
            if case .lowConfidence = outcome, lowConfCount >= 6 {
                outcome = stitcherRef.forceAppendAndReanchor(frame: frame)
                didForceRecover = true
            }
            let shouldRefreshPreview: Bool
            switch outcome {
            case .initialized, .reachedMaxHeight:
                shouldRefreshPreview = true
            case .appended:
                shouldRefreshPreview = allowPreviewRefresh || didForceRecover
            case .unchanged, .lowConfidence, .dimensionMismatch:
                shouldRefreshPreview = false
            }
            let preview = shouldRefreshPreview ? stitcherRef.renderPreviewImage(maxWidthPx: 260) : nil
            return (outcome, stitcherRef.totalWidthPx, stitcherRef.totalHeightPx, stitcherRef.frameCount, preview, didForceRecover)
        }.value

        guard !isStopped, case .capturing = phase else { return }

        let (outcome, w, h, count, previewCG, _) = result
        switch outcome {
        case .initialized:
            consecutiveLowConfidence = 0
            totalWidthPx = w
            totalHeightPx = h
            frameCount = count
            if let previewCG {
                lastPreviewRenderTime = CFAbsoluteTimeGetCurrent()
                previewImage = NSImage(cgImage: previewCG, size: NSSize(width: previewCG.width, height: previewCG.height))
                previewVersion += 1
            }
            if !isAutoScrolling && statusKind != .accessibilityNeeded {
                statusKind = .ready(direction)
            }

        case .appended:
            consecutiveUnchangedDuringAuto = 0
            consecutiveLowConfidence = 0
            totalWidthPx = w
            totalHeightPx = h
            frameCount = count
            if let previewCG {
                lastPreviewRenderTime = CFAbsoluteTimeGetCurrent()
                previewImage = NSImage(cgImage: previewCG, size: NSSize(width: previewCG.width, height: previewCG.height))
                previewVersion += 1
            }
            statusKind = isAutoScrolling ? .autoScrolling : .scrolling

        case .unchanged:
            if isAutoScrolling {
                consecutiveUnchangedDuringAuto += 1
                if consecutiveUnchangedDuringAuto >= 22 {
                    stopAutoScroll(updateStatus: false)
                    statusKind = .reachedBottom
                }
            }

        case .lowConfidence:
            consecutiveLowConfidence += 1
            if consecutiveLowConfidence >= 3 {
                showTooFastHint()
            }

        case .reachedMaxHeight:
            consecutiveLowConfidence = 0
            stopAutoScroll(updateStatus: false)
            totalWidthPx = w
            totalHeightPx = h
            frameCount = count
            if let previewCG {
                lastPreviewRenderTime = CFAbsoluteTimeGetCurrent()
                previewImage = NSImage(cgImage: previewCG, size: NSSize(width: previewCG.width, height: previewCG.height))
                previewVersion += 1
            }
            statusKind = .reachedMaxHeight

        case .dimensionMismatch:
            break
        }
    }

    private func showTooFastHint() {
        statusKind = .tooFast
        tooFastResetTask?.cancel()
        tooFastResetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard let self, !Task.isCancelled, self.statusKind == .tooFast else { return }
            self.statusKind = self.isAutoScrolling ? .autoScrolling : .ready(self.direction)
        }
    }

    private func startAutoScroll() {
        stopAutoScroll(updateStatus: false)
        isAutoScrolling = true
        consecutiveUnchangedDuringAuto = 0
        statusKind = .autoScrolling

        let primaryHeight = NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.main?.frame.height
            ?? 900
        let quartzRect = CoordinateMapper.appKitToQuartz(region.appKitRect, primaryScreenHeight: primaryHeight)
        let targetPoint = CGPoint(x: quartzRect.midX, y: quartzRect.midY)

        if let moveEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: targetPoint,
            mouseButton: .left
        ) {
            moveEvent.post(tap: .cghidEventTap)
        }

        let currentDirection = direction
        let stepPx: Int32 = currentDirection == .vertical
            ? max(42, min(110, Int32(region.appKitRect.height * 0.16)))
            : max(42, min(120, Int32(region.appKitRect.width * 0.16)))
        let intervalNs: UInt64 = 95_000_000 // smooth adaptive cadence (~10.5 steps/s) without manual delay tuning

        autoScrollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.isAutoScrolling, !self.isStopped else { break }
                let wheelEvent: CGEvent?
                switch currentDirection {
                case .vertical:
                    wheelEvent = CGEvent(
                        scrollWheelEvent2Source: nil,
                        units: .pixel,
                        wheelCount: 1,
                        wheel1: -stepPx,
                        wheel2: 0,
                        wheel3: 0
                    )
                case .horizontal:
                    wheelEvent = CGEvent(
                        scrollWheelEvent2Source: nil,
                        units: .pixel,
                        wheelCount: 2,
                        wheel1: 0,
                        wheel2: -stepPx,
                        wheel3: 0
                    )
                }
                if let wheelEvent {
                    wheelEvent.location = targetPoint
                    wheelEvent.post(tap: .cghidEventTap)
                }
                try? await Task.sleep(nanoseconds: intervalNs)
            }
        }
    }

    private func stopAutoScroll(updateStatus: Bool) {
        isAutoScrolling = false
        consecutiveUnchangedDuringAuto = 0
        autoScrollTask?.cancel()
        autoScrollTask = nil
        if updateStatus, statusKind == .autoScrolling {
            statusKind = isCaptureEnabled ? .ready(direction) : .paused
        }
    }
}
