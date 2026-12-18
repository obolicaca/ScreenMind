import AppKit
import AVFoundation
import CaptureEngine
import Combine
import Foundation
import RecorderEngine
import ScreenMindCore
import SwiftUI

@MainActor
final class RecordingStudioViewModel: ObservableObject {
    private unowned let coordinator: AppCoordinator

    // Source clip & player
    @Published private(set) var clip: RecordedClipInfo?
    let player = AVPlayer()
    private var timeObserverToken: Any?
    private var endObserver: NSObjectProtocol?
    private var exportTask: Task<Void, Never>?
    private var frameExtractTask: Task<Void, Never>?
    private var exportGeneration: UInt64 = 0

    // Studio window & layout state
    @Published var studioMode: RecordingStudioMode = .gif
    @Published var splitRatio: Double = SplitPaneLayoutMath.defaultRatio
    @Published var isWindowPinned: Bool = false
    @Published var isShowingFullscreenCinema: Bool = false
    @Published var isShowingDeletePopover: Bool = false

    // Playback state
    @Published var isPlaying: Bool = false
    @Published var currentSourceSeconds: Double = 0
    @Published var playbackRate: Float = 1.0
    @Published var isLoopEnabled: Bool = true
    @Published var isMuted: Bool = false
    @Published var showBeautifyPreview: Bool = true
    @Published var showClickRippleOverlay: Bool = true
    @Published var showKeystrokeOverlay: Bool = true

    // Multi-segment timeline
    @Published var timeline = TimelineDocument(totalDuration: 1.0)

    // Encoding & beautification options
    @Published var gifOptions = GIFExportOptions()
    @Published var videoOptions = VideoExportOptions()
    @Published var beautifyOptions = FrameBeautifyOptions(backdrop: .none, padding: 24) {
        didSet {
            gifOptions.beautify = beautifyOptions
            videoOptions.beautify = beautifyOptions
        }
    }

    // Export progress & recent output tracking
    @Published var isExporting: Bool = false
    @Published var exportProgress: Double = 0
    @Published var lastExportedURL: URL?
    @Published var lastExportSummary: String?
    @Published var errorBanner: String?

    // Cross-module callbacks wired by AppCoordinator+Recorder
    var onPinnedStateChanged: ((Bool) -> Void)?
    var onRequestRestartRecording: (() -> Void)?
    var onRequestOpenSettings: (() -> Void)?
    var onRequestPinFrame: ((CapturedImageAsset) -> Void)?
    var onRequestOCRFrame: ((CapturedImageAsset) -> Void)?
    var onRequestAIFrame: ((CapturedImageAsset) -> Void)?
    var onRequestIngestExportedFile: ((URL) -> Void)?
    var onRequestCopyExportedFile: ((URL) -> Void)?
    var onClipTrashedAndClosed: (() -> Void)?

    static let availablePlaybackRates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0, 4.0]
    static let primaryInlinePlaybackRates: [Float] = [0.5, 1.0, 1.5, 2.0]

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        syncDefaultsFromSettings()
        installPlayerObservers()
    }

    func syncDefaultsFromSettings() {
        let settings = coordinator.settingsStore.settings
        let defaultFormat = RecordingFormat.fromSettingsString(settings.defaultRecordingFormat)
        if defaultFormat == .gif {
            studioMode = .gif
        } else {
            studioMode = .video
            videoOptions.format = defaultFormat
        }
        videoOptions.framesPerSecond = settings.defaultRecordingFPS == 30 ? 30 : 60
    }

    func loadClip(_ clip: RecordedClipInfo) {
        cancelActiveExport()
        frameExtractTask?.cancel()
        frameExtractTask = nil
        cleanupTemporaryMasterClip(excluding: clip.fileURL)
        stopPlayback()
        self.clip = clip
        self.timeline = TimelineDocument(totalDuration: max(0.2, clip.durationSeconds))
        self.currentSourceSeconds = 0
        self.lastExportedURL = nil
        self.lastExportSummary = nil
        self.errorBanner = nil
        self.isExporting = false
        self.exportProgress = 0
        self.isShowingFullscreenCinema = false
        self.isShowingDeletePopover = false
        self.videoOptions.includeAudio = clip.hasAudioTrack
        self.showClickRippleOverlay = clip.showClickRippleHint
        self.showKeystrokeOverlay = clip.showKeystrokeHUDHint

        let item = AVPlayerItem(url: clip.fileURL)
        player.replaceCurrentItem(with: item)
        player.isMuted = isMuted
        seek(toSourceSeconds: 0)
    }

    func cancelActiveExport() {
        exportGeneration &+= 1
        exportTask?.cancel()
        exportTask = nil
        if isExporting {
            isExporting = false
            exportProgress = 0
        }
    }

    func teardownPlayer() {
        cancelActiveExport()
        frameExtractTask?.cancel()
        frameExtractTask = nil
        stopPlayback()
        if let token = timeObserverToken {
            player.removeTimeObserver(token)
            timeObserverToken = nil
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        player.replaceCurrentItem(with: nil)
        cleanupTemporaryMasterClip(excluding: nil)
    }

    /// Removes the temporary master `.mov` file under `/tmp/ScreenMindRecordings/` when replacing or shutting down.
    func cleanupTemporaryMasterClip(excluding keepURL: URL?) {
        guard let masterURL = clip?.fileURL, masterURL != keepURL else { return }
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScreenMindRecordings", isDirectory: true).path
        guard masterURL.path.hasPrefix(tempRoot),
              FileManager.default.fileExists(atPath: masterURL.path) else {
            return
        }
        do {
            try FileManager.default.removeItem(at: masterURL)
        } catch {
            AppLogger.recorder.warning("Failed to clean up temp master clip: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Computed Properties

    var currentEstimatedSize: EstimatedFileSize {
        let pixelSize = clip?.pixelSize ?? CGSize(width: 1920, height: 1080)
        switch studioMode {
        case .gif:
            var opts = gifOptions
            opts.beautify = beautifyOptions
            return RecordingSizeEstimator.estimateGIF(
                durationSeconds: timeline.stitchedDuration,
                sourcePixelSize: pixelSize,
                options: opts
            )
        case .video:
            var opts = videoOptions
            opts.beautify = beautifyOptions
            return RecordingSizeEstimator.estimateVideo(
                durationSeconds: timeline.stitchedDuration,
                sourcePixelSize: pixelSize,
                hasAudio: clip?.hasAudioTrack ?? false,
                options: opts
            )
        }
    }

    var currentOutputPixelSize: CGSize {
        let source = clip?.pixelSize ?? CGSize(width: 1920, height: 1080)
        switch studioMode {
        case .gif:
            var opts = gifOptions
            opts.beautify = beautifyOptions
            return opts.scaledOutputSize(for: source)
        case .video:
            return beautifyOptions.outputPixelSize(for: source)
        }
    }

    var activeFormat: RecordingFormat {
        switch studioMode {
        case .gif: .gif
        case .video: videoOptions.format
        }
    }

    var stitchedCurrentSeconds: Double {
        timeline.stitchedTime(forSourceTime: currentSourceSeconds)
    }

    var hasTrashableExportedFile: Bool {
        guard let url = lastExportedURL else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    // MARK: - Playback Controls

    func togglePlayPause() {
        if isPlaying {
            pausePlayback()
        } else {
            startPlayback()
        }
    }

    func startPlayback() {
        guard clip != nil else { return }
        if let playable = timeline.nextPlayableTime(from: currentSourceSeconds) {
            if abs(playable - currentSourceSeconds) > 0.03 {
                seek(toSourceSeconds: playable)
            }
        } else if let firstStart = timeline.keptSegments.first?.startSeconds {
            seek(toSourceSeconds: firstStart)
        }
        player.isMuted = isMuted
        player.playImmediately(atRate: playbackRate)
        isPlaying = true
    }

    func pausePlayback() {
        player.pause()
        isPlaying = false
    }

    func stopPlayback() {
        player.pause()
        isPlaying = false
    }

    func setPlaybackRate(_ rate: Float) {
        playbackRate = rate
        if isPlaying {
            player.rate = rate
        }
    }

    func cyclePlaybackRate() {
        if let idx = Self.availablePlaybackRates.firstIndex(of: playbackRate) {
            let next = Self.availablePlaybackRates[(idx + 1) % Self.availablePlaybackRates.count]
            setPlaybackRate(next)
        } else {
            setPlaybackRate(1.0)
        }
    }

    func toggleMute() {
        isMuted.toggle()
        player.isMuted = isMuted
    }

    func seek(toSourceSeconds seconds: Double) {
        let clamped = min(max(0, seconds), timeline.totalDuration)
        currentSourceSeconds = clamped
        let cm = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func seek(toStitchedSeconds stitched: Double) {
        let src = timeline.sourceTime(forStitchedTime: stitched)
        seek(toSourceSeconds: src)
    }

    func toggleWindowPinned() {
        isWindowPinned.toggle()
        onPinnedStateChanged?(isWindowPinned)
    }

    // MARK: - Timeline Editing

    func splitAtPlayhead() {
        let lang = coordinator.settingsStore.settings.language
        let palette = coordinator.settingsStore.settings.resolvedPalette
        if timeline.split(at: currentSourceSeconds) {
            ToastHUD.shared.show(
                L10n.text("已在红线处分割片段", "Split segment at playhead", language: lang),
                systemImage: "scissors",
                palette: palette,
                duration: 1.4
            )
        } else {
            ToastHUD.shared.show(
                L10n.text("距分段边缘太近（单段至少保留 0.15s）", "Too close to edge (min segment 0.15s)", language: lang),
                systemImage: "exclamationmark.triangle",
                palette: palette,
                duration: 1.8
            )
        }
    }

    func toggleKeepSegment(id: UUID) {
        let lang = coordinator.settingsStore.settings.language
        let palette = coordinator.settingsStore.settings.resolvedPalette
        let wasKept = timeline.segments.first(where: { $0.id == id })?.isKept ?? true
        if !timeline.toggleKeep(segmentID: id) {
            ToastHUD.shared.show(
                L10n.text("至少需要保留 1 个有效片段", "At least one kept segment is required", language: lang),
                systemImage: "hand.raised",
                palette: palette,
                duration: 1.8
            )
        } else if wasKept {
            // If playhead is now in an excluded segment, jump cleanly to next playable
            if let next = timeline.nextPlayableTime(from: currentSourceSeconds) {
                if abs(next - currentSourceSeconds) > 0.02 {
                    seek(toSourceSeconds: next)
                }
            } else if let first = timeline.keptSegments.first?.startSeconds {
                seek(toSourceSeconds: first)
            }
        }
    }

    func excludeOrRestoreSelectedSegment() {
        guard let selected = timeline.selectedSegmentID else { return }
        toggleKeepSegment(id: selected)
    }

    func resetTimeline() {
        timeline.reset()
        seek(toSourceSeconds: 0)
    }

    // MARK: - Current Frame Actions (Grab PNG / Pin / OCR / AI)

    func captureCurrentFramePNG() {
        guard let clip else { return }
        let lang = coordinator.settingsStore.settings.language
        let palette = coordinator.settingsStore.settings.resolvedPalette
        let sec = currentSourceSeconds
        let beautify = showBeautifyPreview ? beautifyOptions : nil

        frameExtractTask?.cancel()
        frameExtractTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let cgImage = try await self.coordinator.recorderService.extractFrame(
                    from: clip.fileURL,
                    atSeconds: sec,
                    beautify: beautify
                )
                guard !Task.isCancelled else { return }
                let asset = Self.makeCapturedAsset(
                    from: cgImage,
                    title: L10n.text("录屏截帧", "Recording Frame", language: lang)
                )
                if let png = asset.pngData() {
                    await self.coordinator.clipboardService.copyImageMarkedInternal(pngData: png)
                    await self.coordinator.clipboardService.ingestCapturedImage(
                        pngData: png,
                        pixelSize: asset.pixelSize,
                        sourceAppName: AppConstants.appName
                    )
                    ToastHUD.shared.show(
                        L10n.text("已复制当前帧图像到剪贴板", "Copied current frame to clipboard", language: lang),
                        systemImage: "camera.viewfinder",
                        palette: palette
                    )
                }
            } catch is CancellationError {
                return
            } catch {
                self.errorBanner = error.localizedDescription
            }
        }
    }

    func pinCurrentFrame() {
        extractCurrentFrameAndRoute { [weak self] asset in
            self?.onRequestPinFrame?(asset)
        }
    }

    func ocrCurrentFrame() {
        extractCurrentFrameAndRoute { [weak self] asset in
            self?.onRequestOCRFrame?(asset)
        }
    }

    func askAIWithCurrentFrame() {
        extractCurrentFrameAndRoute { [weak self] asset in
            self?.onRequestAIFrame?(asset)
        }
    }

    private func extractCurrentFrameAndRoute(_ handler: @escaping @MainActor (CapturedImageAsset) -> Void) {
        guard let clip else { return }
        let lang = coordinator.settingsStore.settings.language
        let sec = currentSourceSeconds
        let beautify = showBeautifyPreview ? beautifyOptions : nil
        frameExtractTask?.cancel()
        frameExtractTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let cgImage = try await self.coordinator.recorderService.extractFrame(
                    from: clip.fileURL,
                    atSeconds: sec,
                    beautify: beautify
                )
                guard !Task.isCancelled else { return }
                let asset = Self.makeCapturedAsset(
                    from: cgImage,
                    title: L10n.text("录屏关键帧", "Recording Keyframe", language: lang)
                )
                handler(asset)
            } catch is CancellationError {
                return
            } catch {
                self.errorBanner = error.localizedDescription
            }
        }
    }

    // MARK: - Dual-Mode Export & Copy Exported File

    func exportToDisk(overrideMode: ExportSaveMode? = nil) {
        guard let clip, !isExporting else { return }
        let settings = coordinator.settingsStore.settings
        let lang = settings.language
        let palette = settings.resolvedPalette
        let format = activeFormat
        let suggested = Self.timestampedExportFileName(extension: format.fileExtension)

        let destinationURL: URL
        do {
            guard let resolved = try coordinator.exportManager.resolveExportFileURL(
                category: .recording,
                suggestedFileName: suggested,
                allowedContentTypes: [format.contentType],
                settings: settings,
                overrideMode: overrideMode
            ) else {
                return
            }
            destinationURL = resolved
        } catch {
            errorBanner = error.localizedDescription
            return
        }

        runExport(clip: clip, destinationURL: destinationURL, copyAfterExport: false, lang: lang, palette: palette)
    }

    func exportVideo(overrideMode: ExportSaveMode) {
        guard !isExporting else { return }
        studioMode = .video
        exportToDisk(overrideMode: overrideMode)
    }

    func exportGIF(overrideMode: ExportSaveMode) {
        guard !isExporting else { return }
        studioMode = .gif
        exportToDisk(overrideMode: overrideMode)
    }

    func exportCurrentStillFrame(overrideMode: ExportSaveMode) {
        let settings = coordinator.settingsStore.settings
        let lang = settings.language
        let palette = settings.resolvedPalette
        extractCurrentFrameAndRoute { [weak self] asset in
            guard let self else { return }
            guard let pngData = asset.pngData() else {
                ToastHUD.shared.show(
                    L10n.text("静帧 PNG 编码失败", "Failed to encode still frame PNG", language: lang),
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
                return
            }
            do {
                guard let targetURL = try self.coordinator.exportManager.resolveExportFileURL(
                    category: .screenshot,
                    suggestedFileName: Self.timestampedExportFileName(extension: "png"),
                    allowedContentTypes: [.png],
                    settings: settings,
                    overrideMode: overrideMode
                ) else {
                    return
                }
                try pngData.write(to: targetURL, options: .atomic)
                ToastHUD.shared.show(
                    L10n.text("已保存 \(targetURL.lastPathComponent)", "Saved \(targetURL.lastPathComponent)", language: lang),
                    systemImage: "square.and.arrow.down",
                    palette: palette
                )
            } catch {
                self.errorBanner = error.localizedDescription
            }
        }
    }

    func copyExportedToClipboard() {
        guard let clip, !isExporting else { return }
        let settings = coordinator.settingsStore.settings
        let lang = settings.language
        let palette = settings.resolvedPalette
        let format = activeFormat

        // Export into default recording directory (auto-created) so pasted Finder/chat file URL stays valid
        let dir = settings.directoryURL(for: .recording)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            errorBanner = error.localizedDescription
            return
        }
        let targetURL = dir.appendingPathComponent(Self.timestampedExportFileName(extension: format.fileExtension))
        runExport(clip: clip, destinationURL: targetURL, copyAfterExport: true, lang: lang, palette: palette)
    }

    private func runExport(
        clip: RecordedClipInfo,
        destinationURL: URL,
        copyAfterExport: Bool,
        lang: AppLanguage,
        palette: ThemePalette
    ) {
        exportGeneration &+= 1
        let runGen = exportGeneration
        exportTask?.cancel()
        isExporting = true
        exportProgress = 0.02
        errorBanner = nil

        let mode: ClipExportMode
        switch studioMode {
        case .gif:
            var opts = gifOptions
            opts.beautify = beautifyOptions
            mode = .gif(opts)
        case .video:
            var opts = videoOptions
            opts.beautify = beautifyOptions
            mode = .video(opts)
        }

        let request = ClipExportRequest(
            sourceURL: clip.fileURL,
            timeline: timeline,
            mode: mode,
            destinationURL: destinationURL
        )

        exportTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await self.coordinator.recorderService.exportClip(request: request) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self, self.exportGeneration == runGen else { return }
                        self.exportProgress = progress
                    }
                }
                guard self.exportGeneration == runGen, !Task.isCancelled else { return }
                self.isExporting = false
                self.exportProgress = 1.0
                self.exportTask = nil
                self.lastExportedURL = result.outputURL
                let sizeText = RecordingSizeEstimator.formatByteCount(result.fileSizeBytes)
                self.lastExportSummary = "\(result.outputURL.lastPathComponent) · \(sizeText)"

                self.onRequestIngestExportedFile?(result.outputURL)
                if copyAfterExport {
                    self.onRequestCopyExportedFile?(result.outputURL)
                    ToastHUD.shared.show(
                        L10n.text(
                            "已导出并复制 \(result.outputURL.lastPathComponent)（\(sizeText)）",
                            "Exported & copied \(result.outputURL.lastPathComponent) (\(sizeText))",
                            language: lang
                        ),
                        systemImage: "doc.on.doc",
                        palette: palette
                    )
                } else {
                    ToastHUD.shared.show(
                        L10n.text(
                            "已导出 \(result.outputURL.lastPathComponent)（\(sizeText)）",
                            "Exported \(result.outputURL.lastPathComponent) (\(sizeText))",
                            language: lang
                        ),
                        systemImage: "checkmark.circle.fill",
                        palette: palette
                    )
                }
            } catch is CancellationError {
                if self.exportGeneration == runGen {
                    self.isExporting = false
                    self.exportProgress = 0
                    self.exportTask = nil
                }
            } catch {
                guard self.exportGeneration == runGen else { return }
                self.isExporting = false
                self.exportProgress = 0
                self.exportTask = nil
                self.errorBanner = error.localizedDescription
                AppLogger.recorder.error("Export failed: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show(
                    error.localizedDescription,
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
            }
        }
    }

    // MARK: - Safe Trash Deletion (`FR-03.3`)

    func trashLastExportedFile() {
        guard let url = lastExportedURL else { return }
        let lang = coordinator.settingsStore.settings.language
        let palette = coordinator.settingsStore.settings.resolvedPalette
        isShowingDeletePopover = false

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.coordinator.recorderService.trashExportedFile(at: url)
                let name = url.lastPathComponent
                self.lastExportedURL = nil
                self.lastExportSummary = nil
                ToastHUD.shared.show(
                    L10n.text("已将 \(name) 移入废纸篓", "Moved \(name) to Trash", language: lang),
                    systemImage: "trash",
                    palette: palette
                )
            } catch {
                self.errorBanner = error.localizedDescription
            }
        }
    }

    func trashEntireCurrentRecordingAndRestart() {
        cancelActiveExport()
        frameExtractTask?.cancel()
        frameExtractTask = nil
        let lang = coordinator.settingsStore.settings.language
        let palette = coordinator.settingsStore.settings.resolvedPalette
        let sourceURL = clip?.fileURL
        isShowingDeletePopover = false
        stopPlayback()
        player.replaceCurrentItem(with: nil)

        Task { @MainActor [weak self] in
            guard let self else { return }
            if let sourceURL {
                do {
                    try await self.coordinator.recorderService.trashExportedFile(at: sourceURL)
                } catch {
                    AppLogger.recorder.warning("Failed to trash master recording: \(error.localizedDescription, privacy: .public)")
                }
            }
            self.clip = nil
            self.lastExportedURL = nil
            self.lastExportSummary = nil
            ToastHUD.shared.show(
                L10n.text("已将本次录屏移入废纸篓", "Moved recording to Trash", language: lang),
                systemImage: "trash",
                palette: palette
            )
            self.onClipTrashedAndClosed?()
        }
    }

    func openRecordingDirectoryInFinder() {
        let dir = coordinator.settingsStore.settings.directoryURL(for: .recording)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            AppLogger.recorder.warning("Failed to ensure recording directory: \(error.localizedDescription, privacy: .public)")
        }
        if let exported = lastExportedURL, FileManager.default.fileExists(atPath: exported.path) {
            NSWorkspace.shared.activateFileViewerSelecting([exported])
        } else {
            NSWorkspace.shared.open(dir)
        }
    }

    // MARK: - Player Time Observation (Auto-Skip Excluded Segments)

    private func installPlayerObservers() {
        let interval = CMTime(seconds: 1.0 / 30.0, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            guard cmTime.isNumeric else { return }
            let sec = cmTime.seconds
            Task { @MainActor [weak self] in
                self?.handlePlayerTimeTick(sec)
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let endedObjectID = (notification.object as AnyObject?).map(ObjectIdentifier.init)
            Task { @MainActor [weak self] in
                guard let self,
                      let currentItem = self.player.currentItem,
                      endedObjectID == ObjectIdentifier(currentItem) else { return }
                self.handleReachedEndOfKeptSegments()
            }
        }
    }

    private func handlePlayerTimeTick(_ sourceSec: Double) {
        currentSourceSeconds = min(max(0, sourceSec), timeline.totalDuration)
        guard isPlaying else { return }

        if let next = timeline.nextPlayableTime(from: sourceSec, tolerance: 0.025) {
            if next > sourceSec + 0.04 {
                seek(toSourceSeconds: next)
                player.playImmediately(atRate: playbackRate)
            }
        } else {
            handleReachedEndOfKeptSegments()
        }
    }

    private func handleReachedEndOfKeptSegments() {
        if isLoopEnabled, let firstStart = timeline.keptSegments.first?.startSeconds {
            seek(toSourceSeconds: firstStart)
            player.playImmediately(atRate: playbackRate)
            isPlaying = true
        } else {
            pausePlayback()
        }
    }

    // MARK: - Helpers

    static func formatTimecode(_ seconds: Double) -> String {
        let safe = max(0, seconds)
        let mins = Int(safe) / 60
        let secs = safe - Double(mins * 60)
        return String(format: "%02d:%04.1f", mins, secs)
    }

    private static func timestampedExportFileName(extension ext: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "ScreenMind-Rec-\(formatter.string(from: Date())).\(ext)"
    }

    private static func makeCapturedAsset(from cgImage: CGImage, title: String) -> CapturedImageAsset {
        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        let logical = CGSize(width: CGFloat(cgImage.width) / scale, height: CGFloat(cgImage.height) / scale)
        return CapturedImageAsset(
            cgImage: cgImage,
            logicalSize: logical,
            backingScaleFactor: scale,
            sourceTitle: title
        )
    }
}
