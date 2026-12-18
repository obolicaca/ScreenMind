import AppKit
import CaptureEngine
import Foundation
import RecorderEngine
import ScreenMindCore

/// Full Sub-PRD 05 recording orchestration seam on `AppCoordinator`:
/// - `⇧⌘R` / menu bar toggle (idle -> setup overlay, recording -> stop & open 1:1 Studio)
/// - Screenshot / Pin toolbar region handoff (`FR-01.1 Path A`: zero re-selection direct start)
/// - Live telemetry synchronization with Menu Bar status item & active floating HUD
/// - Studio cross-module handoffs (Pin / OCR / AI / Super Clipboard ingest)
/// - Safe teardown on `shutdown()`
@MainActor
extension AppCoordinator {
    func getOrCreateRecordingStudioController() -> RecordingStudioWindowController {
        if let existing = recordingStudioControllerStorage {
            return existing
        }
        let controller = RecordingStudioWindowController(coordinator: self)
        controller.viewModel.onRequestRestartRecording = { [weak self] in
            self?.recordingStudioControllerStorage?.viewModel.cleanupTemporaryMasterClip(excluding: nil)
            self?.recordingStudioControllerStorage?.closeWindow()
            self?.presentRecordingSetupOverlay()
        }
        controller.viewModel.onRequestOpenSettings = { [weak self] in
            self?.openSettings(tab: .capture)
        }
        controller.viewModel.onRequestPinFrame = { [weak self] asset in
            guard let self else { return }
            self.pinWindowManager.pin(asset: asset)
            ToastHUD.shared.show(
                L10n.text("已将录屏当前帧贴图置顶到桌面", "Pinned current frame to desktop", language: self.settingsStore.settings.language),
                systemImage: "pin.fill",
                palette: self.settingsStore.settings.resolvedPalette
            )
        }
        controller.viewModel.onRequestOCRFrame = { [weak self] asset in
            self?.routeAssetToOCR(asset)
        }
        controller.viewModel.onRequestAIFrame = { [weak self] asset in
            self?.routeAssetToAI(asset)
        }
        controller.viewModel.onRequestIngestExportedFile = { [weak self] url in
            guard let self else { return }
            Task { [clipboardService = self.clipboardService] in
                await clipboardService.ingestExportedFile(url: url, sourceAppName: AppConstants.appName)
            }
        }
        controller.viewModel.onRequestCopyExportedFile = { [weak self] url in
            guard let self else { return }
            Task { [clipboardService = self.clipboardService] in
                await clipboardService.copyFileMarkedInternal(url: url)
            }
        }
        controller.viewModel.onClipTrashedAndClosed = { [weak self] in
            self?.recordingStudioControllerStorage?.closeWindow()
            self?.presentRecordingSetupOverlay()
        }
        recordingStudioControllerStorage = controller
        return controller
    }

    /// Triggered by global `⇧⌘R` or menu bar "屏幕录制" tile.
    func handleRecordScreenTrigger() {
        if isRecordingActive {
            stopActiveRecordingAndOpenStudio()
            return
        }
        if isPreparingRecording {
            recordingLaunchTask?.cancel()
            recordingLaunchTask = nil
            isPreparingRecording = false
            recordingHUDController.dismissAll()
            return
        }
        if recordingSetupController.isPresented {
            recordingSetupController.dismiss()
            return
        }
        presentRecordingSetupOverlay()
    }

    func presentRecordingSetupOverlay() {
        onClosePopover?()
        cancelPendingCaptureAndDismissOverlay()
        recordingSetupController.present(settingsStore: settingsStore) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .cancelled:
                break
            case let .start(options):
                self.beginRecordingFlow(options: options)
            }
        }
    }

    /// `FR-01.1 Path A`: Immediate direct recording from Screenshot or Pin toolbar (zero re-selection, zero countdown).
    func startDirectRegionRecording(region: CaptureRegionDescriptor) {
        onClosePopover?()
        if isRecordingActive {
            stopActiveRecordingAndOpenStudio()
            return
        }
        let options = RecordingOptions(
            region: .customRect(region.appKitRect, displayID: region.displayID),
            framesPerSecond: settingsStore.settings.defaultRecordingFPS == 30 ? 30 : 60,
            captureSystemAudio: settingsStore.settings.captureSystemAudioByDefault,
            captureMicrophone: false,
            showClickRipple: true,
            showKeystrokeHUD: true,
            countdownSeconds: 0
        )
        beginRecordingFlow(options: options)
    }

    func beginRecordingFlow(options: RecordingOptions) {
        recordingLaunchTask?.cancel()
        isPreparingRecording = true
        let captureRect = resolveCaptureAppKitRect(for: options.region)
        let palette = settingsStore.settings.resolvedPalette

        wireActiveHUDCallbacks()

        recordingLaunchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isPreparingRecording = false }

            if options.countdownSeconds > 0 {
                let shouldProceed = await self.recordingHUDController.runCountdown(
                    seconds: options.countdownSeconds,
                    over: captureRect,
                    palette: palette,
                    language: self.settingsStore.settings.language
                )
                guard shouldProceed, !Task.isCancelled else { return }
            }

            // Present excluded border & HUD first so we know their exact windowNumbers for SCContentFilter exclusion
            self.recordingHUDController.prepareAndPresent(
                captureAppKitRect: captureRect,
                options: options,
                settingsStore: self.settingsStore
            )

            // Allow one WindowServer compositing cycle so countdown is completely cleared and
            // border/HUD windowNumbers are registered in SCShareableContent before frame 0.
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard !Task.isCancelled else {
                self.recordingHUDController.dismissAll()
                return
            }

            var finalOptions = options
            finalOptions.excludedWindowNumbers = self.recordingHUDController.excludedWindowNumbers

            do {
                try await self.recorderService.startRecording(options: finalOptions)
                guard !Task.isCancelled else {
                    await self.recorderService.discardCurrentRecording()
                    self.recordingHUDController.dismissAll()
                    return
                }
                self.markScreenRecordingGrantedForRecorder()
                self.isRecordingActive = true
                self.isRecordingPaused = false
                self.recordingElapsedText = "00:00"
                self.startRecordingTelemetryListener()
                self.startRecordingErrorListener()
            } catch is CancellationError {
                self.recordingHUDController.dismissAll()
                self.resetRecordingBannerState()
            } catch let error as ScreenMindError {
                self.recordingHUDController.dismissAll()
                self.resetRecordingBannerState()
                if case .permissionDenied(.screenRecording) = error {
                    self.permissions = self.permissionChecker.currentStatus()
                    self.presentScreenRecordingPermissionAlertForRecorder()
                } else if case .permissionDenied(.microphone) = error {
                    self.permissions = self.permissionChecker.currentStatus()
                    ToastHUD.shared.show(
                        error.localizedDescription,
                        systemImage: "mic.slash",
                        palette: palette
                    )
                    self.permissionChecker.openSystemSettings(for: .microphone)
                } else {
                    AppLogger.recorder.error("Recording start failed: \(error.localizedDescription, privacy: .public)")
                    ToastHUD.shared.show(
                        error.localizedDescription,
                        systemImage: "exclamationmark.triangle",
                        palette: palette
                    )
                }
            } catch {
                self.recordingHUDController.dismissAll()
                self.resetRecordingBannerState()
                AppLogger.recorder.error("Unexpected recording start failure: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show(
                    L10n.text(
                        "启动录屏失败：\(error.localizedDescription)",
                        "Failed to start recording: \(error.localizedDescription)",
                        language: self.settingsStore.settings.language
                    ),
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
            }
        }
    }

    func toggleActiveRecordingPause() {
        guard isRecordingActive else { return }
        let shouldResume = isRecordingPaused
        Task { @MainActor [weak self] in
            guard let self else { return }
            if shouldResume {
                await self.recorderService.resumeRecording()
                guard self.isRecordingActive else { return }
                self.isRecordingPaused = false
            } else {
                await self.recorderService.pauseRecording()
                guard self.isRecordingActive else { return }
                self.isRecordingPaused = true
            }
        }
    }

    func discardActiveRecordingAndRestartSetup() {
        recordingLaunchTask?.cancel()
        recordingLaunchTask = nil
        recordingTelemetryTask?.cancel()
        recordingTelemetryTask = nil
        recordingErrorTask?.cancel()
        recordingErrorTask = nil
        recordingHUDController.dismissAll()
        resetRecordingBannerState()

        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.recorderService.discardCurrentRecording()
            self.presentRecordingSetupOverlay()
        }
    }

    func stopActiveRecordingAndOpenStudio() {
        guard isRecordingActive else { return }
        let palette = settingsStore.settings.resolvedPalette
        let lang = settingsStore.settings.language

        recordingLaunchTask?.cancel()
        recordingLaunchTask = nil
        recordingTelemetryTask?.cancel()
        recordingTelemetryTask = nil
        recordingErrorTask?.cancel()
        recordingErrorTask = nil
        recordingHUDController.dismissAll()
        resetRecordingBannerState()

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                if let clip = try await self.recorderService.stopRecording() {
                    self.lastStatusBanner = L10n.text(
                        "录屏完成（\(RecordingStudioViewModel.formatTimecode(clip.durationSeconds))）",
                        "Recording saved (\(RecordingStudioViewModel.formatTimecode(clip.durationSeconds)))",
                        language: lang
                    )
                    self.getOrCreateRecordingStudioController().present(clip: clip)
                } else {
                    ToastHUD.shared.show(
                        L10n.text("录屏时长过短，未生成视频片段", "Recording too short to save", language: lang),
                        systemImage: "exclamationmark.triangle",
                        palette: palette
                    )
                }
            } catch {
                AppLogger.recorder.error("Stop recording failed: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show(
                    error.localizedDescription,
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
            }
        }
    }

    func shutdownRecorderComponents() {
        recordingLaunchTask?.cancel()
        recordingLaunchTask = nil
        recordingTelemetryTask?.cancel()
        recordingTelemetryTask = nil
        recordingErrorTask?.cancel()
        recordingErrorTask = nil
        recordingSetupController.dismiss()
        recordingHUDController.dismissAll()
        recordingStudioControllerStorage?.shutdown()
        resetRecordingBannerState()
    }

    // MARK: - Private Helpers

    private func wireActiveHUDCallbacks() {
        recordingHUDController.onTogglePause = { [weak self] in
            self?.toggleActiveRecordingPause()
        }
        recordingHUDController.onDiscardAndRestart = { [weak self] in
            self?.discardActiveRecordingAndRestartSetup()
        }
        recordingHUDController.onStopAndEdit = { [weak self] in
            self?.stopActiveRecordingAndOpenStudio()
        }
    }

    private func startRecordingTelemetryListener() {
        recordingTelemetryTask?.cancel()
        recordingTelemetryTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let stream = await self.recorderService.telemetryStream()
            for await telemetry in stream {
                if Task.isCancelled { break }
                self.recordingHUDController.updateTelemetry(telemetry)
                self.isRecordingPaused = telemetry.isPaused
                let secs = max(0, Int(telemetry.elapsedSeconds.rounded(.down)))
                self.recordingElapsedText = String(format: "%02d:%02d", secs / 60, secs % 60)
            }
        }
    }

    private func startRecordingErrorListener() {
        recordingErrorTask?.cancel()
        recordingErrorTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let stream = await self.recorderService.streamErrorStream()
            for await message in stream {
                if Task.isCancelled { break }
                self.recordingTelemetryTask?.cancel()
                self.recordingTelemetryTask = nil
                self.recordingHUDController.dismissAll()
                self.resetRecordingBannerState()
                let lang = self.settingsStore.settings.language
                ToastHUD.shared.show(
                    L10n.text("录屏意外中断：\(message)", "Recording interrupted: \(message)", language: lang),
                    systemImage: "exclamationmark.triangle",
                    palette: self.settingsStore.settings.resolvedPalette,
                    duration: 3.0
                )
            }
        }
    }

    private func resetRecordingBannerState() {
        isRecordingActive = false
        isRecordingPaused = false
        recordingElapsedText = "00:00"
    }

    private func resolveCaptureAppKitRect(for region: RecordingRegionMode) -> CGRect {
        if let custom = region.customAppKitRect {
            return custom
        }
        if let displayID = region.displayID,
           let matched = NSScreen.screens.first(where: { screen in
               (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
                   .map { CGDirectDisplayID($0.uint32Value) == displayID } ?? false
           }) {
            return matched.frame
        }
        return NSScreen.main?.frame ?? NSScreen.screens.first?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }
}
