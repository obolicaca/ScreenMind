import Foundation
import ScreenMindCore
import Testing

@Suite("ScreenMindCore Extensions & Settings")
struct ScreenMindCoreTests {
    @Test("Default hotkey actions match finalized 8 Carbon hotkeys")
    func defaultHotkeyActions() {
        #expect(HotkeyAction.allCases.count == 8)
        #expect(HotkeyAction.captureArea.defaultShortcutDescription == "⇧⌘A")
        #expect(HotkeyAction.ocrArea.defaultShortcutDescription == "⇧⌘O")
        #expect(HotkeyAction.askActiveWindow.defaultShortcutDescription == "⌥⌘A")
        #expect(HotkeyAction.togglePins.defaultShortcutDescription == "⌥⌘P")
        #expect(HotkeyAction.repeatLastCapture.defaultShortcutDescription == "⌃⇧⌘A")
        #expect(HotkeyAction.colorPicker.defaultShortcutDescription == "⌃⌘C")
    }

    @Test("Build configuration isolates local LocalProxy defaults to DEBUG only (ADR-0004)")
    func buildIsolatedLocalProxyDefaults() {
        let settings = AppSettings()
        #if DEBUG
        #expect(settings.customAIBaseURL == "http://127.0.0.1:8000/v1")
        #expect(settings.defaultAIModelName == "openai/gpt-4o")
        #else
        #expect(settings.customAIBaseURL.isEmpty)
        #expect(settings.defaultAIModelName.isEmpty)
        #endif
    }

    @Test("Legacy persisted AppSettings JSON without new Sub-PRD 03 keys decodes with safe defaults")
    func legacySettingsDecodeCompatibility() throws {
        let legacyJSON = """
        {
          "theme": "citrus_frost",
          "defaultAIProviderID": "claude",
          "defaultAIModelName": "claude-3-7-sonnet-latest",
          "customAIBaseURL": "https://api.anthropic.com",
          "autoCopyAfterOCR": false
        }
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJSON.utf8))
        #expect(decoded.theme == .citrusFrost)
        #expect(decoded.defaultAIProviderID == "claude")
        #expect(decoded.defaultAIModelName == "claude-3-7-sonnet-latest")
        #expect(decoded.autoCopyAfterOCR == false)
        #expect(decoded.splitWindowRatio == 0.5)
        #expect(decoded.splitWindowWidth == 1080)
        #expect(decoded.customSearchEngines.isEmpty)
        #expect(decoded.searxngBaseURL == "http://127.0.0.1:8080")
        #expect(decoded.voiceInputEngine == .appleSpeech)
        #expect(decoded.voiceInputLocaleID == "zh-CN")
        #expect(decoded.voiceAutoSendAfterRecognition == false)
        #expect(decoded.voiceAutoStopSilenceSeconds == 2.5)
        #expect(decoded.voiceWhisperReuseAIProvider == true)
        #expect(decoded.voiceWhisperModelName == "whisper-1")
    }

    @Test("Keychain secret key names isolate MCP tokens and per-variable env secrets")
    func secretKeyNamespaces() {
        #expect(SecretKey.aiProviderAPIKey(providerID: "openAICompatible").accountName == "ai.provider.openAICompatible")
        #expect(SecretKey.voiceAPIKey.accountName == "voice.transcription.apiKey")
        #expect(SecretKey.mcpToken(serverName: "github").accountName == "mcp.server.github")
        #expect(SecretKey.mcpEnvSecret(serverName: "github", keyName: "GITHUB_TOKEN").accountName == "mcp.server.github.env.GITHUB_TOKEN")
    }

    @Test("Domain errors produce actionable Chinese descriptions for AI and MCP failures")
    func domainErrorMessages() {
        let missing = ScreenMindError.aiConfigurationMissing("未配置 API Key")
        #expect(missing.errorDescription?.contains("未配置") == true)
        #expect(missing.recoverySuggestion != nil)

        let mcpErr = ScreenMindError.mcpToolExecutionFailed("权限被拒绝")
        #expect(mcpErr.errorDescription?.contains("MCP") == true)
    }

    @Test("SplitPaneLayoutMath pixel-locks titlebar segmented center seam to divider at 50% and during 32%–68% drag")
    func splitPaneLayoutCenterSeam() {
        let defaultWidth: CGFloat = 1080
        let centerAtHalf = SplitPaneLayoutMath.segmentedCenterX(
            totalWidth: defaultWidth,
            ratio: 0.5,
            segmentedWidth: 198
        )
        let dividerAtHalf = SplitPaneLayoutMath.dividerCenterX(totalWidth: defaultWidth, ratio: 0.5)
        #expect(abs(centerAtHalf - dividerAtHalf) < 0.01)
        #expect(abs(dividerAtHalf - 540) <= 1.0)

        // Clamps extreme ratios to 0.32...0.68
        #expect(SplitPaneLayoutMath.clampedRatio(0.10, totalWidth: 1080) == 0.32)
        #expect(SplitPaneLayoutMath.clampedRatio(0.95, totalWidth: 1080) == 0.68)

        // Tracks drag smoothly at 0.42
        let divider42 = SplitPaneLayoutMath.dividerCenterX(totalWidth: 1080, ratio: 0.42)
        let seg42 = SplitPaneLayoutMath.segmentedCenterX(totalWidth: 1080, ratio: 0.42, segmentedWidth: 198)
        #expect(abs(seg42 - divider42) < 0.01)

        // Find-in-page UTF-16 ranges handle CJK & case-insensitive ASCII cleanly
        let ranges = SplitPaneLayoutMath.findMatchNSRanges(in: "Hello ScreenMind, screenmind 识字", query: "screenmind")
        #expect(ranges.count == 2)
        #expect(ranges[0].location == 6)
        #expect(ranges[1].location == 18)
    }

    @Test("Switching AI providers preserves each provider's Base URL and model without cross-leaking")
    func providerSwitchDoesNotLeakBaseURL() {
        var settings = AppSettings()
        settings.defaultAIProviderID = "openAICompatible"
        settings.customAIBaseURL = "http://127.0.0.1:8000/v1"
        settings.defaultAIModelName = "openai/gpt-4o"

        // Switching to Claude must resolve Anthropic's official endpoint, NOT 127.0.0.1:8000/v1
        settings.switchActiveProvider(to: "claude")
        #expect(settings.customAIBaseURL == "https://api.anthropic.com")
        #expect(settings.defaultAIModelName == "claude-3-7-sonnet-latest")

        // Switching to Ollama resolves Ollama localhost
        settings.switchActiveProvider(to: "ollama")
        #expect(settings.customAIBaseURL == "http://127.0.0.1:11434")

        // Switching back to openAICompatible restores the previously saved LocalProxy URL & model
        settings.switchActiveProvider(to: "openAICompatible")
        #expect(settings.customAIBaseURL == "http://127.0.0.1:8000/v1")
        #expect(settings.defaultAIModelName == "openai/gpt-4o")
    }

    @Test("PermissionSnapshot distinguishes Screen Recording readiness from optional Accessibility auto-paste")
    func permissionSnapshotCaptureReadiness() {
        let captureOnly = PermissionSnapshot(screenRecording: true, accessibility: false, microphone: false)
        #expect(captureOnly.isCaptureReady == true)
        #expect(captureOnly.isCoreReady == false)

        let none = PermissionSnapshot(screenRecording: false, accessibility: true, microphone: true)
        #expect(none.isCaptureReady == false)
    }

    @Test("FloatingTooltipLayoutMath centers on anchor, clamps at screen edges, and flips vertically when cramped")
    func floatingTooltipPlacementAndClamping() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let tipSize = CGSize(width: 140, height: 26)

        // Centered below top toolbar button
        let topAnchor = CGRect(x: 700, y: 830, width: 28, height: 28)
        let below = FloatingTooltipLayoutMath.placement(
            anchorScreenRect: topAnchor,
            tooltipSize: tipSize,
            preferredEdge: .bottom,
            visibleScreenFrame: screen
        )
        #expect(below.resolvedEdge == .bottom)
        #expect(abs(below.frame.midX - topAnchor.midX) <= 1.0)
        #expect(below.frame.maxY <= topAnchor.minY)

        // Right-edge button with .trailing alignment aligns right edges flush and stays inside screen margin
        let rightEdgeAnchor = CGRect(x: 1380, y: 830, width: 28, height: 28)
        let trailingAligned = FloatingTooltipLayoutMath.placement(
            anchorScreenRect: rightEdgeAnchor,
            tooltipSize: tipSize,
            preferredEdge: .bottom,
            alignment: .trailing,
            visibleScreenFrame: screen
        )
        #expect(abs(trailingAligned.frame.maxX - rightEdgeAnchor.maxX) <= 1.0)
        #expect(trailingAligned.frame.maxX <= screen.maxX - FloatingTooltipLayoutMath.screenMargin)

        // Bottom-edge button preferring .bottom must flip up to .top
        let bottomAnchor = CGRect(x: 500, y: 12, width: 28, height: 28)
        let flippedUp = FloatingTooltipLayoutMath.placement(
            anchorScreenRect: bottomAnchor,
            tooltipSize: tipSize,
            preferredEdge: .bottom,
            visibleScreenFrame: screen
        )
        #expect(flippedUp.resolvedEdge == .top)
        #expect(flippedUp.frame.minY >= bottomAnchor.maxY)

        // Top-edge button preferring .top must flip down to .bottom
        let nearTopAnchor = CGRect(x: 500, y: 874, width: 28, height: 24)
        let flippedDown = FloatingTooltipLayoutMath.placement(
            anchorScreenRect: nearTopAnchor,
            tooltipSize: tipSize,
            preferredEdge: .top,
            visibleScreenFrame: screen
        )
        #expect(flippedDown.resolvedEdge == .bottom)
        #expect(flippedDown.frame.maxY <= nearTopAnchor.minY)
    }

    @Test("AnnotationToolbarContract guarantees parity between selection overlay and pin inline edit with zero shadows")
    func annotationToolbarParityAndZeroShadowPolicy() {
        let overlayActions = AnnotationToolbarContract.actionIDs(for: .selectionOverlay)
        let pinActions = AnnotationToolbarContract.actionIDs(for: .pinInlineEdit)
        #expect(overlayActions == pinActions)
        #expect(pinActions == [.pin, .scrollCapture, .startRecording, .ocr, .askAI, .cancel, .save, .copyOnly, .complete])
        #expect(AnnotationToolbarContract.usesWindowShadow == false)
        #expect(AnnotationToolbarContract.usesCardDropShadow == false)
    }

    @Test("OCRTextContainerSpec never collapses to zero width in monospace code view even when initial SwiftUI bounds are zero")
    func ocrTextContainerSpecMonospaceNonZeroBounds() {
        let zeroInitMono = OCRTextContainerSpec.compute(viewportSize: .zero, isMonospace: true)
        #expect(zeroInitMono.widthTracksTextView == false)
        #expect(zeroInitMono.horizontallyResizable == true)
        #expect(zeroInitMono.containerSize.width >= 1_000_000)
        #expect(zeroInitMono.minimumTextViewSize.width >= 220)
        #expect(zeroInitMono.minimumTextViewSize.height >= 120)

        let plain = OCRTextContainerSpec.compute(viewportSize: CGSize(width: 460, height: 520), isMonospace: false)
        #expect(plain.widthTracksTextView == true)
        #expect(plain.horizontallyResizable == false)
        #expect(plain.containerSize.width == 460)
    }

    @Test("SplitPaneLayoutMath right-pane collapse keeps left anchor steady and re-expands safely within screen")
    func splitPaneRightCollapseAndExpandGeometry() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let expanded = CGRect(x: 180, y: 100, width: 1080, height: 700)

        let collapsed = SplitPaneLayoutMath.frameForRightPaneToggle(
            currentFrame: expanded,
            expanding: false,
            splitRatio: 0.50,
            savedExpandedWidth: 1080,
            visibleScreenFrame: screen
        )
        #expect(collapsed.origin.x == 180)
        #expect(collapsed.width == 538)
        #expect(collapsed.height == 700)

        let reExpanded = SplitPaneLayoutMath.frameForRightPaneToggle(
            currentFrame: collapsed,
            expanding: true,
            splitRatio: 0.50,
            savedExpandedWidth: 1080,
            visibleScreenFrame: screen
        )
        #expect(reExpanded.origin.x == 180)
        #expect(reExpanded.width == 1080)

        // Near right edge clamps back inside visible screen frame
        let nearRightCollapsed = CGRect(x: 860, y: 100, width: 538, height: 700)
        let clampedExpanded = SplitPaneLayoutMath.frameForRightPaneToggle(
            currentFrame: nearRightCollapsed,
            expanding: true,
            splitRatio: 0.50,
            savedExpandedWidth: 1080,
            visibleScreenFrame: screen
        )
        #expect(clampedExpanded.width == 1080)
        #expect(clampedExpanded.maxX <= screen.maxX - SplitPaneLayoutMath.screenEdgeMargin)
    }

    @Test("AppLanguage defaults to Simplified Chinese, switches live via L10n, and normalizes legacy translation targets")
    func localizationAndTranslationTargetNormalization() throws {
        let settings = AppSettings()
        #expect(settings.language == .zhHans)
        #expect(L10n.text("识别结果", "OCR Result", language: .zhHans) == "识别结果")
        #expect(L10n.text("识别结果", "OCR Result", language: .en) == "OCR Result")

        let legacyJSON = Data("{\"theme\":\"citrus_frost\",\"defaultTranslateTarget\":\"自动（中 ↔ 英）\",\"defaultRecordingFPS\":99}".utf8)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        #expect(decoded.language == .zhHans)
        #expect(decoded.defaultTranslateTarget == "简体中文")
        #expect(decoded.defaultRecordingFPS == 60)

        #expect(SplitPaneLayoutMath.normalizedTranslationTarget("自动（中 ↔ 英）") == "简体中文")
        #expect(SplitPaneLayoutMath.normalizedTranslationTarget("英文") == "English")
        #expect(SplitPaneLayoutMath.normalizedTranslationTarget("English") == "English")
        #expect(SplitPaneLayoutMath.normalizedTranslationTarget("日语") == "日本語")
        #expect(SplitPaneLayoutMath.normalizedTranslationTarget("未知语言") == "简体中文")

        // All core settings enums must return distinct localized Chinese & English strings
        for theme in AppTheme.allCases {
            #expect(theme.localizedDisplayName(for: .zhHans) != theme.localizedDisplayName(for: .en))
            #expect(theme.localizedSummary(for: .zhHans) != theme.localizedSummary(for: .en))
        }
        for action in HotkeyAction.allCases {
            #expect(action.localizedTitle(for: .zhHans) != action.localizedTitle(for: .en))
        }
        for mode in ExportSaveMode.allCases {
            #expect(mode.localizedDisplayName(for: .zhHans) != mode.localizedDisplayName(for: .en))
        }
        for layout in ClipboardInitialLayout.allCases {
            #expect(layout.localizedDisplayName(for: .zhHans) != layout.localizedDisplayName(for: .en))
        }
        for mask in MaskBlurStyle.allCases {
            #expect(mask.localizedDisplayName(for: .zhHans) != mask.localizedDisplayName(for: .en))
        }
    }

    @Test("ComposerReturnKeyBehavior submits on plain Return, inserts newline on Cmd/Shift/Option+Return, and respects IME")
    func composerReturnKeyContract() {
        #expect(
            ComposerReturnKeyBehavior.action(
                keyCode: 36,
                hasShift: false,
                hasCommand: false,
                hasOption: false,
                hasControl: false,
                hasMarkedText: false
            ) == .submit
        )
        #expect(
            ComposerReturnKeyBehavior.action(
                keyCode: 76,
                hasShift: false,
                hasCommand: false,
                hasOption: false,
                hasControl: false,
                hasMarkedText: false
            ) == .submit
        )
        #expect(
            ComposerReturnKeyBehavior.action(
                keyCode: 36,
                hasShift: true,
                hasCommand: false,
                hasOption: false,
                hasControl: false,
                hasMarkedText: false
            ) == .insertNewline
        )
        #expect(
            ComposerReturnKeyBehavior.action(
                keyCode: 36,
                hasShift: false,
                hasCommand: true,
                hasOption: false,
                hasControl: false,
                hasMarkedText: false
            ) == .insertNewline
        )
        #expect(
            ComposerReturnKeyBehavior.action(
                keyCode: 36,
                hasShift: false,
                hasCommand: false,
                hasOption: true,
                hasControl: false,
                hasMarkedText: false
            ) == .insertNewline
        )
        #expect(
            ComposerReturnKeyBehavior.action(
                keyCode: 36,
                hasShift: false,
                hasCommand: false,
                hasOption: false,
                hasControl: false,
                hasMarkedText: true
            ) == .passthrough
        )
        #expect(
            ComposerReturnKeyBehavior.action(
                keyCode: 36,
                hasShift: false,
                hasCommand: true,
                hasOption: false,
                hasControl: false,
                hasMarkedText: true
            ) == .passthrough
        )
    }
}
