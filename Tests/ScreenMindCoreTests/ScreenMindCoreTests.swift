import Foundation
import ScreenMindCore
import Security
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

    @Test("Custom global hotkeys validate modifiers, detect conflicts, persist, and reset cleanly")
    func customGlobalHotkeysLifecycle() throws {
        // Plain letter or Shift-only letter must not be accepted as a global hotkey
        let plainA = KeyCombo(keyCode: 0, carbonModifiers: 0)
        #expect(plainA.isValidGlobalHotkey == false)
        let shiftOnlyA = KeyCombo(keyCode: 0, carbonModifiers: KeyCombo.carbonModifiers(command: false, option: false, control: false, shift: true))
        #expect(shiftOnlyA.isValidGlobalHotkey == false)

        // Command+Option+S and bare F5 are valid global hotkeys
        let optCmdS = KeyCombo(
            keyCode: 1, // kVK_ANSI_S
            carbonModifiers: KeyCombo.carbonModifiers(command: true, option: true, control: false, shift: false)
        )
        #expect(optCmdS.isValidGlobalHotkey == true)
        #expect(optCmdS.displayString == "⌥⌘S")

        let f5 = KeyCombo(keyCode: 96, carbonModifiers: 0) // kVK_F5
        #expect(f5.isValidGlobalHotkey == true)
        #expect(f5.displayString == "F5")

        // Setting, conflict detection, JSON round-trip, and reset
        var settings = AppSettings()
        #expect(settings.hasAnyCustomHotkeys == false)
        #expect(settings.shortcutDisplay(for: .captureArea) == "⇧⌘A")

        // Conflict with ocrArea default (⇧⌘O)
        #expect(settings.conflictingAction(for: HotkeyAction.ocrArea.defaultKeyCombo, excluding: .captureArea) == .ocrArea)
        #expect(settings.conflictingAction(for: HotkeyAction.ocrArea.defaultKeyCombo, excluding: .ocrArea) == nil)

        settings.setCustomHotkey(optCmdS, for: .captureArea)
        #expect(settings.hasCustomHotkey(for: .captureArea) == true)
        #expect(settings.hasAnyCustomHotkeys == true)
        #expect(settings.shortcutDisplay(for: .captureArea) == "⌥⌘S")
        #expect(settings.conflictingAction(for: optCmdS, excluding: .ocrArea) == .captureArea)

        // Setting back to default clears custom override
        settings.setCustomHotkey(HotkeyAction.captureArea.defaultKeyCombo, for: .captureArea)
        #expect(settings.hasCustomHotkey(for: .captureArea) == false)
        #expect(settings.hasAnyCustomHotkeys == false)

        // Persistence round-trip
        settings.setCustomHotkey(f5, for: .recordScreen)
        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)
        #expect(decoded.shortcutDisplay(for: .recordScreen) == "F5")
        #expect(decoded.hasCustomHotkey(for: .recordScreen) == true)

        var mutableDecoded = decoded
        mutableDecoded.resetAllHotkeys()
        #expect(mutableDecoded.hasAnyCustomHotkeys == false)
        #expect(mutableDecoded.shortcutDisplay(for: .recordScreen) == "⇧⌘R")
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

    @Test("Six built-in themes expose exact raw values, glass/polarity flags, and bilingual L10n strings")
    func sixBuiltInThemesAndLocalization() {
        #expect(AppTheme.allCases == [.appleMonochrome, .citrusFrost, .liquidCrystal, .mistFrosted, .obsidianSmoked, .sakuraMist])
        #expect(AppTheme.allCases.count == 6)

        // Classic solid vs Liquid Glass & Frosted classification
        #expect(AppTheme.appleMonochrome.isGlass == false)
        #expect(AppTheme.appleMonochrome.isDarkSurface == false)
        #expect(AppTheme.citrusFrost.isGlass == false)
        #expect(AppTheme.citrusFrost.isDarkSurface == false)

        #expect(AppTheme.liquidCrystal.isGlass == true)
        #expect(AppTheme.liquidCrystal.isDarkSurface == true)
        #expect(AppTheme.liquidCrystal.supportsReadingSurfaceToggle == false)
        var legacyLiquidSettings = AppSettings()
        legacyLiquidSettings.theme = .liquidCrystal
        legacyLiquidSettings.liquidCrystalReadingMode = .ivoryCard
        #expect(legacyLiquidSettings.resolvedPalette == AppTheme.liquidCrystal.palette(readingMode: .pureGlass))

        #expect(AppTheme.mistFrosted.isGlass == true)
        #expect(AppTheme.mistFrosted.isDarkSurface == false)
        #expect(AppTheme.mistFrosted.supportsReadingSurfaceToggle == false)

        #expect(AppTheme.obsidianSmoked.isGlass == true)
        #expect(AppTheme.obsidianSmoked.isDarkSurface == true)
        #expect(AppTheme.obsidianSmoked.supportsReadingSurfaceToggle == false)

        #expect(AppTheme.sakuraMist.isGlass == true)
        #expect(AppTheme.sakuraMist.isDarkSurface == false)
        #expect(AppTheme.sakuraMist.supportsReadingSurfaceToggle == false)

        for theme in AppTheme.allCases {
            #expect(!theme.localizedDisplayName(for: .zhHans).isEmpty)
            #expect(!theme.localizedDisplayName(for: .en).isEmpty)
            #expect(theme.localizedDisplayName(for: .zhHans) != theme.localizedDisplayName(for: .en))
            #expect(theme.localizedIconDisplayName(for: .zhHans) != theme.localizedIconDisplayName(for: .en))
            #expect(theme.localizedKindTag(for: .zhHans) != theme.localizedKindTag(for: .en))
            #expect(theme.localizedCardSubtitle(for: .zhHans) != theme.localizedCardSubtitle(for: .en))
            #expect(theme.localizedSummary(for: .zhHans) != theme.localizedSummary(for: .en))
        }

        #expect(GlassReadingSurfaceMode.allCases == [.pureGlass, .ivoryCard])
        for mode in GlassReadingSurfaceMode.allCases {
            #expect(mode.localizedTitle(for: .zhHans) != mode.localizedTitle(for: .en))
            #expect(mode.localizedDescription(for: .zhHans) != mode.localizedDescription(for: .en))
        }
    }

    @Test("Liquid Crystal reading surface toggle switches between frosted glass white ink (default) and soft white dark ink cleanly")
    func liquidCrystalReadingSurfaceModesAndContrast() {
        let pureGlassPalette = AppTheme.liquidCrystal.palette(readingMode: .pureGlass)
        #expect(pureGlassPalette.isGlass == true)
        #expect(pureGlassPalette.isDarkSurface == true)
        #expect(pureGlassPalette.isReadSurfaceDark == true)
        #expect(pureGlassPalette.hasLuminousRim == true)
        #expect(pureGlassPalette.readTextPrimaryHex == 0xFFFFFF)
        #expect(pureGlassPalette.surfaceReadHex == 0x1A2321)
        #expect(AppTheme.liquidCrystal.palette == pureGlassPalette)

        let ivoryPalette = AppTheme.liquidCrystal.palette(readingMode: .ivoryCard)
        #expect(ivoryPalette.isGlass == true)
        #expect(ivoryPalette.isDarkSurface == true)
        #expect(ivoryPalette.isReadSurfaceDark == false)
        #expect(ivoryPalette.hasLuminousRim == true)
        #expect(ivoryPalette.readTextPrimaryHex == 0x141A1F)
        #expect(ivoryPalette.surfaceReadHex == 0xF8FAFC)
        #expect(ivoryPalette.surfaceReadAlpha >= 0.90)

        // Contrast guard across all 5 themes & both Liquid Crystal reading modes
        // (UI accent buttons >= 3.5:1; reading & window body text >= 7.0:1 WCAG AAA)
        let palettes: [ThemePalette] = AppTheme.allCases.map { $0.palette(readingMode: .pureGlass) } + [ivoryPalette]
        for palette in palettes {
            let accentContrast = Self.contrastRatio(palette.accentForegroundHex, palette.accentPrimaryHex)
            #expect(accentContrast >= 3.5, "Accent foreground/background contrast too low: \(accentContrast)")

            let effectiveReadBg = Self.alphaComposite(
                foreground: palette.surfaceReadHex,
                alpha: palette.surfaceReadAlpha,
                over: palette.bgWindowHex
            )
            let readContrast = Self.contrastRatio(palette.readTextPrimaryHex, effectiveReadBg)
            #expect(readContrast >= 7.0, "Reading surface text contrast too low: \(readContrast)")

            let shellContrast = Self.contrastRatio(palette.textPrimaryHex, palette.bgWindowHex)
            #expect(shellContrast >= 7.0, "Window shell text contrast too low: \(shellContrast)")
        }
    }

    @Test("AppSettings persists all 6 themes and Liquid Crystal reading mode while staying compatible with legacy JSON")
    func sixThemesSettingsPersistenceAndLegacyDecode() throws {
        // Legacy JSON missing `liquidCrystalReadingMode` and `logoStyle` defaults cleanly
        let legacyJSON = Data("{\"theme\":\"apple_monochrome\"}".utf8)
        let decodedLegacy = try JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        #expect(decodedLegacy.theme == .appleMonochrome)
        #expect(decodedLegacy.liquidCrystalReadingMode == .pureGlass)
        #expect(decodedLegacy.logoStyle == .sFlowFlame)
        #expect(decodedLegacy.resolvedPalette == AppTheme.appleMonochrome.palette)

        // Round-trip all 6 themes & reading modes
        for theme in AppTheme.allCases {
            for mode in GlassReadingSurfaceMode.allCases {
                var settings = AppSettings()
                settings.theme = theme
                settings.liquidCrystalReadingMode = mode
                let encoded = try JSONEncoder().encode(settings)
                let decoded = try JSONDecoder().decode(AppSettings.self, from: encoded)
                #expect(decoded.theme == theme)
                #expect(decoded.liquidCrystalReadingMode == mode)
                #expect(decoded.resolvedPalette == theme.palette(readingMode: .pureGlass))
            }
        }
    }

    @Test("AppLogoStyle exposes S-Flow Flame and Capture Flame with bilingual labels and lossless persistence")
    @MainActor
    func appLogoStylePersistenceAndLocalization() throws {
        #expect(AppLogoStyle.allCases == [.sFlowFlame, .captureFlame])
        for style in AppLogoStyle.allCases {
            #expect(!style.localizedTitle(for: .zhHans).isEmpty)
            #expect(!style.localizedTitle(for: .en).isEmpty)
            #expect(style.localizedTitle(for: .zhHans) != style.localizedTitle(for: .en))
            #expect(style.localizedSubtitle(for: .zhHans) != style.localizedSubtitle(for: .en))
        }

        let suiteName = "com.screenmind.tests.logo.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(userDefaults: defaults, storageKey: "settings.logo.test")
        #expect(store.settings.logoStyle == .sFlowFlame)
        store.settings.logoStyle = .captureFlame

        let reloaded = SettingsStore(userDefaults: defaults, storageKey: "settings.logo.test")
        #expect(reloaded.settings.logoStyle == .captureFlame)
    }

    @Test("SplitPaneLayoutMath.normalizedTranslationSource normalizes legacy, empty, and localized source strings")
    func translationSourceNormalization() {
        #expect(SplitPaneLayoutMath.normalizedTranslationSource("") == "自动检测")
        #expect(SplitPaneLayoutMath.normalizedTranslationSource("   ") == "自动检测")
        #expect(SplitPaneLayoutMath.normalizedTranslationSource("Auto Detect") == "自动检测")
        #expect(SplitPaneLayoutMath.normalizedTranslationSource("自动识别") == "自动检测")
        #expect(SplitPaneLayoutMath.normalizedTranslationSource("自动检测") == "自动检测")
        #expect(SplitPaneLayoutMath.normalizedTranslationSource("英文") == "English")
        #expect(SplitPaneLayoutMath.normalizedTranslationSource("English") == "English")
        #expect(SplitPaneLayoutMath.normalizedTranslationSource("Japanese") == "日本語")
        #expect(SplitPaneLayoutMath.normalizedTranslationSource("韩语") == "한국어")
        #expect(SplitPaneLayoutMath.normalizedTranslationSource("Traditional Chinese") == "繁體中文")
        #expect(SplitPaneLayoutMath.normalizedTranslationSource("中文") == "简体中文")
    }

    @Test("All 6 themes enforce dark tooltip AAA contrast, danger token, accent polarity, and Sakura Mist / Obsidian invariants")
    func sixThemesSemanticTokensAndPolarityInvariants() {
        let palettes: [(String, ThemePalette)] = AppTheme.allCases.map {
            ($0.rawValue, $0.palette(readingMode: .pureGlass))
        } + [("liquid_crystal_ivory", AppTheme.liquidCrystal.palette(readingMode: .ivoryCard))]

        for (label, palette) in palettes {
            #expect(palette.dangerButtonFillHex == 0xDC2626, "Unexpected danger fill for \(label)")
            #expect(
                palette.selectionStrokeHex == palette.accentPrimaryHex,
                "Selection stroke must harmonize with theme accent for \(label)"
            )

            let tooltipContrast = Self.contrastRatio(palette.tooltipForegroundHex, palette.tooltipBackgroundHex)
            #expect(tooltipContrast >= 7.0, "Tooltip contrast too low for \(label): \(tooltipContrast)")
            #expect(Self.relativeLuminance(palette.tooltipBackgroundHex) < 0.12, "Tooltip bg must stay dark for \(label)")

            let fgLuminance = Self.relativeLuminance(palette.accentForegroundHex)
            #expect(palette.isAccentForegroundDark == (fgLuminance < 0.35), "Accent foreground polarity mismatch for \(label)")
        }

        // Liquid Crystal & Sakura Mist use dark ink on bright/pastel accent; classic & mist use light ink on accent
        #expect(AppTheme.liquidCrystal.palette.isAccentForegroundDark == true)
        #expect(AppTheme.sakuraMist.palette.isAccentForegroundDark == true)
        #expect(AppTheme.appleMonochrome.palette.isAccentForegroundDark == false)
        #expect(AppTheme.citrusFrost.palette.isAccentForegroundDark == false)
        #expect(AppTheme.mistFrosted.palette.isAccentForegroundDark == false)

        // Sakura Mist frosted blush optics & high-contrast accentInk guard (prevents faint pink-on-light text)
        let sakura = AppTheme.sakuraMist.palette
        #expect(sakura.isGlass == true)
        #expect(sakura.isDarkSurface == false)
        #expect(sakura.isReadSurfaceDark == false)
        #expect(sakura.windowTintAlpha <= 0.50)
        #expect(sakura.paneAltTintAlpha <= 0.25)
        #expect(sakura.accentPrimaryHex == 0xF28BB0)
        #expect(sakura.accentForegroundHex == 0x3D1627)
        #expect(sakura.accentInkHex == 0xB83264)
        #expect(sakura.readAccentHex == 0xB83264)
        #expect(Self.contrastRatio(sakura.accentForegroundHex, sakura.accentPrimaryHex) >= 6.5)
        #expect(Self.contrastRatio(sakura.accentInkHex, sakura.bgWindowHex) >= 4.5)
        #expect(Self.contrastRatio(sakura.accentInkHex, sakura.cardSurfaceHex) >= 5.0)

        // Obsidian Smoked uses dark gray smoked frosted read surface (never pure pitch black)
        let obsidian = AppTheme.obsidianSmoked.palette
        #expect(obsidian.isDarkSurface == true)
        #expect(obsidian.isReadSurfaceDark == true)
        #expect(obsidian.surfaceReadHex != 0x000000)
    }

    @Test("Reading-surface accent and semantic status tokens satisfy WCAG AA (>= 4.5:1) across all 6 themes including Liquid Crystal ivoryCard")
    func readingSurfaceStatusAndAccentTokensMeetWCAGAA() {
        let palettes: [(String, ThemePalette)] = AppTheme.allCases.map {
            ($0.rawValue, $0.palette(readingMode: .pureGlass))
        } + [("liquid_crystal_ivory", AppTheme.liquidCrystal.palette(readingMode: .ivoryCard))]

        for (label, palette) in palettes {
            let effectiveReadBg = Self.alphaComposite(
                foreground: palette.surfaceReadHex,
                alpha: palette.surfaceReadAlpha,
                over: palette.bgWindowHex
            )

            let accentRatio = Self.contrastRatio(palette.readAccentHex, effectiveReadBg)
            let successRatio = Self.contrastRatio(palette.readStatusSuccessHex, effectiveReadBg)
            let warningRatio = Self.contrastRatio(palette.readStatusWarningHex, effectiveReadBg)
            let dangerRatio = Self.contrastRatio(palette.readStatusDangerHex, effectiveReadBg)

            #expect(accentRatio >= 4.5, "readAccentHex contrast too low for \(label): \(accentRatio)")
            #expect(successRatio >= 4.5, "readStatusSuccessHex contrast too low for \(label): \(successRatio)")
            #expect(warningRatio >= 4.5, "readStatusWarningHex contrast too low for \(label): \(warningRatio)")
            #expect(dangerRatio >= 4.5, "readStatusDangerHex contrast too low for \(label): \(dangerRatio)")
        }
    }

    @Test("RecordingStudio titlebar segmented center never overlaps 322pt left title cluster at 960pt minWidth")
    func recordingStudioTitlebarMinWidthNoOverlap() {
        let minWidth: CGFloat = 960
        let leftReserved: CGFloat = 322
        let rightReserved: CGFloat = 104

        for segmentedWidth in [CGFloat(296), CGFloat(316)] {
            let centerX = SplitPaneLayoutMath.segmentedCenterX(
                totalWidth: minWidth,
                ratio: 0.50,
                segmentedWidth: segmentedWidth,
                leftReservedWidth: leftReserved,
                rightReservedWidth: rightReserved
            )
            let segMinX = centerX - segmentedWidth / 2
            let segMaxX = centerX + segmentedWidth / 2
            #expect(segMinX >= leftReserved, "Segmented control (\(segMinX)) overlaps left titlebar (\(leftReserved)) for width \(segmentedWidth)")
            #expect(segMaxX <= minWidth - rightReserved, "Segmented control (\(segMaxX)) overlaps right toolbar for width \(segmentedWidth)")
        }
    }

    @Test("KeychainStore caches reads in session RAM, checks existence via metadata-only hasSecret, and replaces cleanly on save/delete")
    func keychainStoreSessionCacheAndMetadataHasSecret() throws {
        let store = KeychainStore(service: "com.screenmind.tests.keychain.\(UUID().uuidString)")
        let key = SecretKey.aiProviderAPIKey(providerID: "openAICompatible")
        defer {
            try? store.delete(for: key)
            store.clearSessionCache()
        }

        #expect(store.readCachedOnly(for: key) == nil)
        #expect(store.hasSecret(for: key) == false)
        #expect(store.canReadSilently(for: key) == true)

        try store.save("sk-first-value", for: key)
        #expect(store.readCachedOnly(for: key) == "sk-first-value")
        #expect(store.hasSecret(for: key) == true)
        #expect(store.canReadSilently(for: key) == true)

        // Clear RAM cache and verify metadata-only hasSecret & canReadSilently still recognize v2 item without priming plaintext cache
        store.clearSessionCache()
        #expect(store.readCachedOnly(for: key) == nil)
        #expect(store.hasSecret(for: key) == true)
        #expect(store.canReadSilently(for: key) == true)
        #expect(store.readCachedOnly(for: key) == nil)

        // Reading primes the RAM cache
        #expect(try store.read(for: key) == "sk-first-value")
        #expect(store.readCachedOnly(for: key) == "sk-first-value")

        // Overwrite replaces item and updates cache
        try store.save("sk-second-value", for: key)
        #expect(store.readCachedOnly(for: key) == "sk-second-value")
        store.clearSessionCache()
        #expect(try store.read(for: key) == "sk-second-value")

        // Delete removes both persisted item and RAM cache
        try store.delete(for: key)
        #expect(store.readCachedOnly(for: key) == nil)
        #expect(store.hasSecret(for: key) == false)
        #expect(try store.read(for: key) == nil)
    }

    @Test("KeychainStore.canReadSilently returns false for legacy items missing the v2 signing marker")
    func keychainStoreDetectsLegacyUnmigratedItemWithoutPrompting() throws {
        let testService = "com.screenmind.tests.legacy.\(UUID().uuidString)"
        let store = KeychainStore(service: testService)
        let key = SecretKey.aiProviderAPIKey(providerID: "openAICompatible")
        defer {
            try? store.delete(for: key)
            store.clearSessionCache()
        }

        // Insert a legacy item without kSecAttrComment (simulating pre-certificate Dec 16 item)
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: testService,
            kSecAttrAccount as String: key.accountName,
            kSecValueData as String: Data("sk-legacy-value".utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        #expect(SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess)

        #expect(store.hasSecret(for: key) == true)
        #expect(store.canReadSilently(for: key) == false)
        #expect(store.readCachedOnly(for: key) == nil)

        // Saving via KeychainStore upgrades the item to v2 so silent reads are permitted afterwards
        try store.save("sk-legacy-value", for: key)
        store.clearSessionCache()
        #expect(store.canReadSilently(for: key) == true)
    }

    @Test("HotKeyManager.teardown() is idempotent and safely clears registrations on MainActor")
    @MainActor
    func hotKeyManagerTeardownIdempotency() {
        let manager = HotKeyManager()
        manager.teardown()
        manager.unregisterAll()
        manager.teardown()
    }

    @Test("Translation language names localize cleanly across ZH/EN and ExportDestinationManager formats CJK-ASCII spacing")
    @MainActor
    func translationLanguageNamesAndExportPanelSpacing() {
        #expect(SplitPaneLayoutMath.localizedTranslationLanguageName("自动检测", language: .en) == "Auto-detect")
        #expect(SplitPaneLayoutMath.localizedTranslationLanguageName("自动检测", language: .en, compact: true) == "Auto")
        #expect(SplitPaneLayoutMath.localizedTranslationLanguageName("简体中文", language: .en) == "Simplified Chinese")
        #expect(SplitPaneLayoutMath.localizedTranslationLanguageName("简体中文", language: .en, compact: true) == "Chinese")
        #expect(SplitPaneLayoutMath.localizedTranslationLanguageName("繁體中文", language: .en) == "Traditional Chinese")
        #expect(SplitPaneLayoutMath.localizedTranslationLanguageName("日本語", language: .en) == "Japanese")
        #expect(SplitPaneLayoutMath.localizedTranslationLanguageName("한국어", language: .en) == "Korean")
        #expect(SplitPaneLayoutMath.localizedTranslationLanguageName("简体中文", language: .zhHans) == "简体中文")

        #expect(ExportDestinationManager.localizedSavePanelTitle(for: .recording, language: .zhHans) == "选择录屏与 GIF 保存位置")
        #expect(ExportDestinationManager.localizedDefaultFolderTitle(for: .recording, language: .zhHans) == "自定义录屏与 GIF 默认保存路径")
        #expect(ExportDestinationManager.localizedSavePanelTitle(for: .screenshot, language: .zhHans) == "选择截图保存位置")
        #expect(ExportDestinationManager.localizedSavePanelTitle(for: .recording, language: .en) == "Choose Save Location for Recordings & GIF")
    }

    @Test("Dark glass accentInkHex achieves WCAG AA >= 4.5:1 contrast over accentSoftColor badges")
    func darkGlassAccentInkContrastOnAccentSoftBadges() {
        for theme in [AppTheme.liquidCrystal, AppTheme.obsidianSmoked] {
            let palette = theme.palette
            #expect(palette.accentInkHex == 0xBAE6FD)
            let cardOverWindow = Self.alphaComposite(
                foreground: palette.cardSurfaceHex,
                alpha: palette.cardSurfaceAlpha,
                over: palette.bgWindowHex
            )
            let badgeBg = Self.alphaComposite(
                foreground: palette.accentSoftHex,
                alpha: palette.accentSoftAlpha,
                over: cardOverWindow
            )
            let ratio = Self.contrastRatio(palette.accentInkHex, badgeBg)
            #expect(ratio >= 4.5, "accentInkHex contrast on accentSoft badge too low for \(theme.rawValue): \(ratio)")
        }
    }

    @Test("FloatingTooltipLayoutMath.isPointerInsideAnchor rejects orphaned anchors after window collapse")
    func floatingTooltipPointerGuardRejectsOrphanedAnchors() {
        let collapsedButton = CGRect(x: 890, y: 258, width: 26, height: 26)
        // Inside button & within 4pt border tolerance
        #expect(FloatingTooltipLayoutMath.isPointerInsideAnchor(pointerPoint: CGPoint(x: 903, y: 271), anchorScreenRect: collapsedButton))
        #expect(FloatingTooltipLayoutMath.isPointerInsideAnchor(pointerPoint: CGPoint(x: 887, y: 271), anchorScreenRect: collapsedButton))
        // Pointer left behind at old 960pt expanded position (x=1383) after collapsing to 480pt
        #expect(!FloatingTooltipLayoutMath.isPointerInsideAnchor(pointerPoint: CGPoint(x: 1383, y: 271), anchorScreenRect: collapsedButton))
        // Degenerate / null anchor rects
        #expect(!FloatingTooltipLayoutMath.isPointerInsideAnchor(pointerPoint: CGPoint(x: 0, y: 0), anchorScreenRect: .zero))
        #expect(!FloatingTooltipLayoutMath.isPointerInsideAnchor(pointerPoint: CGPoint(x: 0, y: 0), anchorScreenRect: .null))
    }

    @Test("Light-theme statusSuccessHex and statusWarningHex achieve WCAG AA >= 4.5:1 over cards and control fills")
    func lightThemeStatusColorsMeetWCAGAA() {
        let lightThemes: [AppTheme] = [.appleMonochrome, .citrusFrost, .mistFrosted, .sakuraMist]
        for theme in lightThemes {
            let palette = theme.palette
            let cardBg = Self.alphaComposite(
                foreground: palette.cardSurfaceHex,
                alpha: palette.cardSurfaceAlpha,
                over: palette.bgWindowHex
            )
            let controlBg = Self.alphaComposite(
                foreground: palette.controlFillHex,
                alpha: palette.controlFillAlpha,
                over: palette.bgWindowHex
            )
            let successOnCard = Self.contrastRatio(palette.statusSuccessHex, cardBg)
            let successOnControl = Self.contrastRatio(palette.statusSuccessHex, controlBg)
            let warningOnCard = Self.contrastRatio(palette.statusWarningHex, cardBg)
            let warningOnControl = Self.contrastRatio(palette.statusWarningHex, controlBg)

            #expect(successOnCard >= 4.5, "statusSuccessHex on card too low for \(theme.rawValue): \(successOnCard)")
            #expect(successOnControl >= 4.5, "statusSuccessHex on controlFill too low for \(theme.rawValue): \(successOnControl)")
            #expect(warningOnCard >= 4.5, "statusWarningHex on card too low for \(theme.rawValue): \(warningOnCard)")
            #expect(warningOnControl >= 4.5, "statusWarningHex on controlFill too low for \(theme.rawValue): \(warningOnControl)")
        }
    }

    @Test("SlimScrollbarLayoutMath places thumb at bottom when scrolled to bottom and at top when scrolled to top")
    func slimScrollbarVerticalAndHorizontalOrientationMapping() {
        let trackBounds = CGRect(x: 0, y: 0, width: 11, height: 300)
        let topRawKnob = CGRect(x: 0, y: 0, width: 11, height: 60)
        let bottomRawKnob = CGRect(x: 0, y: 240, width: 11, height: 60)

        // Top-down layer (both SwiftUI NSHostingView-inherited flipped & AppKit flipped NSScroller):
        // y=0 is visual top, y=bounds.height is visual bottom.
        let topThumb = SlimScrollbarLayoutMath.verticalThumbFrame(
            bounds: trackBounds,
            rawKnob: topRawKnob,
            thickness: 7.0,
            edgeMargin: 1.5,
            endInset: 5.0,
            isLayerTopDown: true
        )
        let bottomThumb = SlimScrollbarLayoutMath.verticalThumbFrame(
            bounds: trackBounds,
            rawKnob: bottomRawKnob,
            thickness: 7.0,
            edgeMargin: 1.5,
            endInset: 5.0,
            isLayerTopDown: true
        )

        #expect(topThumb != nil)
        #expect(bottomThumb != nil)
        if let topThumb, let bottomThumb {
            #expect(topThumb.minY == 5.0)
            #expect(bottomThumb.maxY == trackBounds.height - 5.0)
            #expect(bottomThumb.minY > topThumb.minY)
        }

        // Non-flipped layer (y=0 is visual bottom, y=bounds.height is visual top):
        let bottomThumbNonFlipped = SlimScrollbarLayoutMath.verticalThumbFrame(
            bounds: trackBounds,
            rawKnob: bottomRawKnob,
            thickness: 7.0,
            edgeMargin: 1.5,
            endInset: 5.0,
            isLayerTopDown: false
        )
        #expect(bottomThumbNonFlipped?.minY == 5.0)

        // Horizontal scroller hugs visual bottom edge in both coordinate polarities
        let hBounds = CGRect(x: 0, y: 0, width: 300, height: 11)
        let hRightKnob = CGRect(x: 240, y: 0, width: 60, height: 11)
        let hThumbTopDown = SlimScrollbarLayoutMath.horizontalThumbFrame(
            bounds: hBounds,
            rawKnob: hRightKnob,
            thickness: 7.0,
            edgeMargin: 1.5,
            endInset: 5.0,
            isLayerTopDown: true
        )
        #expect(hThumbTopDown?.maxX == 295.0)
        #expect(hThumbTopDown?.minY == 2.5)

        // Direct drag mapping: top -> 0.0, midpoint -> 0.5, bottom -> 1.0, out-of-bounds clamped
        #expect(SlimScrollbarLayoutMath.dragFraction(pointerAxis: 25, thumbLength: 40, trackLength: 250, endInset: 5, grabOffset: 20) == 0.0)
        #expect(abs(SlimScrollbarLayoutMath.dragFraction(pointerAxis: 125, thumbLength: 40, trackLength: 250, endInset: 5, grabOffset: 20) - 0.5) < 0.001)
        #expect(SlimScrollbarLayoutMath.dragFraction(pointerAxis: 225, thumbLength: 40, trackLength: 250, endInset: 5, grabOffset: 20) == 1.0)
        #expect(SlimScrollbarLayoutMath.dragFraction(pointerAxis: -50, thumbLength: 40, trackLength: 250, endInset: 5, grabOffset: 20) == 0.0)
        #expect(SlimScrollbarLayoutMath.dragFraction(pointerAxis: 400, thumbLength: 40, trackLength: 250, endInset: 5, grabOffset: 20) == 1.0)
    }

    @Test("ImagePreviewZoomMath fits large images inside screen bounds, avoids upscaling small images, and clamps zoom/pan")
    func imagePreviewLightboxZoomAndWindowMath() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

        // Large Retina screenshot (2880 x 1800 @2x = 1440 x 900 logical) stays within 86% x 84% of screen
        let largeFrame = ImagePreviewZoomMath.initialWindowFrame(
            imagePixelSize: CGSize(width: 2880, height: 1800),
            backingScale: 2.0,
            visibleScreenFrame: screen
        )
        #expect(largeFrame.width <= floor(screen.width * 0.86))
        #expect(largeFrame.height <= floor(screen.height * 0.84))
        #expect(largeFrame.minX >= screen.minX + 12)
        #expect(largeFrame.maxX <= screen.maxX - 12)
        #expect(largeFrame.minY >= screen.minY + 12)
        #expect(largeFrame.maxY <= screen.maxY - 12)

        // Small image never upscales beyond 1.0 on fit
        let smallFit = ImagePreviewZoomMath.fitScale(
            imageSize: CGSize(width: 300, height: 200),
            viewportSize: CGSize(width: 900, height: 600)
        )
        #expect(smallFit == 1.0)

        // Large image fits proportionally
        let bigFit = ImagePreviewZoomMath.fitScale(
            imageSize: CGSize(width: 2000, height: 1000),
            viewportSize: CGSize(width: 1000, height: 800)
        )
        #expect(bigFit == 0.5)

        // Scale clamping & stepped zoom
        #expect(ImagePreviewZoomMath.clampScale(0.05) == ImagePreviewZoomMath.minScale)
        #expect(ImagePreviewZoomMath.clampScale(12.0) == ImagePreviewZoomMath.maxScale)
        #expect(ImagePreviewZoomMath.steppedScale(from: 1.0, zoomIn: true) == 1.25)
        #expect(ImagePreviewZoomMath.steppedScale(from: 1.0, zoomIn: false) == 0.8)

        // Pan clamping: fits -> zero offset; oversized -> clamped to half overflow
        let noOverflowPan = ImagePreviewZoomMath.clampPanOffset(
            CGSize(width: 100, height: -80),
            scaledImageSize: CGSize(width: 400, height: 300),
            viewportSize: CGSize(width: 600, height: 500)
        )
        #expect(noOverflowPan == .zero)

        let overflowPan = ImagePreviewZoomMath.clampPanOffset(
            CGSize(width: 500, height: -500),
            scaledImageSize: CGSize(width: 1000, height: 800),
            viewportSize: CGSize(width: 600, height: 400)
        )
        #expect(overflowPan == CGSize(width: 200, height: -200))
    }

    @Test("MarkdownPlainTextStripper removes Markdown syntax while preserving readable structure and code lines")
    func markdownPlainTextStripping() {
        let md = """
        ## 核心要点

        - **触发时机**：每次 `git commit` 后[查看文档](https://example.com)
        - *斜体*与~~删除线~~

        > 引用说明

        ```swift
        let x = 1 + 2
        ```
        """
        let plain = MarkdownPlainTextStripper.strip(md)
        #expect(plain.contains("核心要点"))
        #expect(!plain.contains("##"))
        #expect(plain.contains("• 触发时机：每次 git commit 后查看文档"))
        #expect(!plain.contains("**"))
        #expect(!plain.contains("https://example.com"))
        #expect(plain.contains("斜体与删除线"))
        #expect(plain.contains("引用说明"))
        #expect(!plain.contains("```"))
        #expect(plain.contains("let x = 1 + 2"))
    }

    @Test("ChatTimestampFormatter formats today, yesterday, and older dates bilingually")
    func chatTimestampFormatting() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 14, minute: 30))!
        let todayDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 9, minute: 5))!
        let yesterdayDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 16, minute: 57))!
        let olderDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 8, minute: 12))!

        #expect(ChatTimestampFormatter.format(todayDate, relativeTo: now, calendar: cal, language: .zhHans) == "今天 09:05")
        #expect(ChatTimestampFormatter.format(yesterdayDate, relativeTo: now, calendar: cal, language: .zhHans) == "昨天 16:57")
        #expect(ChatTimestampFormatter.format(olderDate, relativeTo: now, calendar: cal, language: .zhHans) == "12/15 08:12")
        #expect(ChatTimestampFormatter.format(todayDate, relativeTo: now, calendar: cal, language: .en) == "Today 09:05")
        #expect(ChatTimestampFormatter.format(yesterdayDate, relativeTo: now, calendar: cal, language: .en) == "Yesterday 16:57")
    }

    @Test("CompactPopoverLayoutMath enforces 10pt tokens, 6-theme harmonized surfaces (no stark white/black), flips when clipped, and clamps inside multi-display screens")
    func compactPopoverLayoutMathAndTokens() {
        #expect(CompactPopoverTokens.cornerRadius == 10.0)
        #expect(CompactPopoverTokens.itemCornerRadius == 6.5)

        // All 6 themes must have theme-harmonized popover surfaces (never stark pure white/black) with >= 7:1 text contrast
        for theme in AppTheme.allCases {
            let p = theme.palette
            #expect(p.popoverSurfaceHex != 0xFFFFFF, "\(theme.rawValue) popover surface should be theme-tinted, not stark white")
            #expect(p.popoverSurfaceHex != 0x000000, "\(theme.rawValue) popover surface should be theme-tinted, not pure black")
            let ratio = Self.contrastRatio(p.textPrimaryHex, p.popoverSurfaceHex)
            #expect(ratio >= 7.0, "\(theme.rawValue) popover primary text contrast too low: \(ratio)")
        }

        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let content = CGSize(width: 200, height: 140)

        // Centered anchor with plenty of room below -> places below with 6pt gap
        let midAnchor = CGRect(x: 620, y: 500, width: 30, height: 24)
        let below = CompactPopoverLayoutMath.frame(
            anchorScreenRect: midAnchor,
            contentSize: content,
            preferredEdge: .bottom,
            visibleScreenFrame: screen
        )
        #expect(below.maxY == midAnchor.minY - CompactPopoverTokens.anchorGap)
        #expect(below.minX >= screen.minX + CompactPopoverTokens.screenMargin)
        #expect(below.maxX <= screen.maxX - CompactPopoverTokens.screenMargin)

        // Anchor near bottom edge -> flips automatically above anchor
        let lowAnchor = CGRect(x: 620, y: 40, width: 30, height: 24)
        let flippedUp = CompactPopoverLayoutMath.frame(
            anchorScreenRect: lowAnchor,
            contentSize: content,
            preferredEdge: .bottom,
            visibleScreenFrame: screen
        )
        #expect(flippedUp.minY == lowAnchor.maxY + CompactPopoverTokens.anchorGap)

        // Anchor near top-right corner -> flips down and clamps inside right edge
        let topRightAnchor = CGRect(x: 1400, y: 860, width: 24, height: 24)
        let topRight = CompactPopoverLayoutMath.frame(
            anchorScreenRect: topRightAnchor,
            contentSize: content,
            preferredEdge: .top,
            visibleScreenFrame: screen
        )
        #expect(topRight.maxY <= topRightAnchor.minY)
        #expect(topRight.maxX == screen.maxX - CompactPopoverTokens.screenMargin)

        // Secondary display with negative X coordinates
        let leftScreen = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let leftEdgeAnchor = CGRect(x: -1910, y: 600, width: 24, height: 24)
        let clampedLeft = CompactPopoverLayoutMath.frame(
            anchorScreenRect: leftEdgeAnchor,
            contentSize: content,
            preferredEdge: .bottom,
            visibleScreenFrame: leftScreen
        )
        #expect(clampedLeft.minX == leftScreen.minX + CompactPopoverTokens.screenMargin)
    }

    private static func alphaComposite(foreground: UInt32, alpha: Double, over background: UInt32) -> UInt32 {
        let a = min(max(alpha, 0), 1)
        func blend(_ fg: UInt32, _ bg: UInt32) -> UInt32 {
            let v = Double(fg) * a + Double(bg) * (1.0 - a)
            return UInt32(min(255, max(0, Int(v.rounded()))))
        }
        let r = blend((foreground >> 16) & 0xFF, (background >> 16) & 0xFF)
        let g = blend((foreground >> 8) & 0xFF, (background >> 8) & 0xFF)
        let b = blend(foreground & 0xFF, background & 0xFF)
        return (r << 16) | (g << 8) | b
    }

    private static func relativeLuminance(_ hex: UInt32) -> Double {
        func linearize(_ channel: UInt32) -> Double {
            let c = Double(channel & 0xFF) / 255.0
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = linearize(hex >> 16)
        let g = linearize(hex >> 8)
        let b = linearize(hex)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    private static func contrastRatio(_ fgHex: UInt32, _ bgHex: UInt32) -> Double {
        let l1 = relativeLuminance(fgHex)
        let l2 = relativeLuminance(bgHex)
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }
}
