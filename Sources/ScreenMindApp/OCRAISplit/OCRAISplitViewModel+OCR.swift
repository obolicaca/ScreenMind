import AIEngine
import AppKit
import CaptureEngine
import AVFoundation
import Foundation
import OCREngine
import ScreenMindCore
import UniformTypeIdentifiers

extension OCRAISplitViewModel {
    func applyEditedOriginalImage(_ asset: CapturedImageAsset, rerunOCR: Bool) {
        self.capturedAsset = asset
        self.capturedPNGData = asset.pngData()
        self.showOriginalImageDrawer = true
        self.ocrErrorBanner = nil
        if rerunOCR {
            Task { [weak self] in
                await self?.runLocalOCRForCurrentImage()
            }
        }
    }

    func applyOCRResult(_ result: OCRResult) {
        ocrEngineLabel = result.usedAIEnhancement
            ? L10n.text("VLM 视觉增强", "VLM Vision", language: settings.language)
            : "Vision"
        ocrDurationMs = result.durationMilliseconds
        detectedLanguageTags = result.detectedLanguageDisplayTags
        initialRawOCRText = result.text
        preMergeTextSnapshot = nil
        isLineBreakMerged = false

        if !result.usedAIEnhancement && settings.mergeOCRLineBreaksByDefault {
            preMergeTextSnapshot = result.text
            ocrText = OCRTextProcessor.mergeParagraphLineBreaks(result.text)
            isLineBreakMerged = true
        } else {
            ocrText = result.text
        }
        isRunningLocalOCR = false
    }

    func runLocalOCRForCurrentImage(generation expectedGen: UInt64? = nil) async {
        let runGen = expectedGen ?? {
            localOCRGeneration &+= 1
            return localOCRGeneration
        }()
        guard let pngData = capturedPNGData else {
            if localOCRGeneration == runGen {
                isRunningLocalOCR = false
            }
            return
        }
        do {
            let result = try await coordinator.ocrService.recognizeLocal(imageData: pngData)
            guard !Task.isCancelled, localOCRGeneration == runGen else { return }
            applyOCRResult(result)
            if settings.autoCopyAfterOCR && !result.text.isEmpty {
                copyTextToSystemPasteboard(ocrText, showToast: false)
                await coordinator.clipboardService.ingestCapturedText(ocrText, sourceAppName: AppConstants.appName)
            }
        } catch is CancellationError {
            if localOCRGeneration == runGen {
                isRunningLocalOCR = false
            }
        } catch {
            guard localOCRGeneration == runGen else { return }
            isRunningLocalOCR = false
            ocrErrorBanner = error.localizedDescription
        }
    }

    // MARK: - Left OCR Toolbar Actions

    func toggleMergeLineBreaks() {
        let lang = settings.language
        if isLineBreakMerged, let snapshot = preMergeTextSnapshot {
            ocrText = snapshot
            preMergeTextSnapshot = nil
            isLineBreakMerged = false
            ToastHUD.shared.show(L10n.text("已恢复原始换行", "Restored original line breaks", language: lang), systemImage: "arrow.uturn.backward", palette: palette)
        } else {
            preMergeTextSnapshot = ocrText
            ocrText = OCRTextProcessor.mergeParagraphLineBreaks(ocrText)
            isLineBreakMerged = true
            ToastHUD.shared.show(L10n.text("已智能合并段落断行", "Merged paragraph line breaks", language: lang), systemImage: "text.alignleft", palette: palette)
        }
    }

    func cleanExtraWhitespace() {
        ocrText = OCRTextProcessor.cleanExtraWhitespace(ocrText)
        ToastHUD.shared.show(L10n.text("已清理多余空格", "Cleaned extra whitespace", language: settings.language), systemImage: "wand.and.rays", palette: palette)
    }

    func cycleFontSize() {
        let sizes: [CGFloat] = [13.5, 15.0, 17.0]
        if let idx = sizes.firstIndex(where: { abs($0 - fontSize) < 0.1 }) {
            fontSize = sizes[(idx + 1) % sizes.count]
        } else {
            fontSize = sizes[0]
        }
    }

    func toggleSpeakLeftOCR() {
        if isSpeakingLeft {
            speechSynthesizer.stopSpeaking(at: .immediate)
            isSpeakingLeft = false
            return
        }
        let textToSpeak = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !textToSpeak.isEmpty else { return }
        speechSynthesizer.stopSpeaking(at: .immediate)
        isSpeakingTranslation = false
        speechSynthesizer.speak(AVSpeechUtterance(string: textToSpeak))
        isSpeakingLeft = true
    }

    func toggleSpeakTranslation() {
        if isSpeakingTranslation {
            speechSynthesizer.stopSpeaking(at: .immediate)
            isSpeakingTranslation = false
            return
        }
        let textToSpeak = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !textToSpeak.isEmpty else { return }
        speechSynthesizer.stopSpeaking(at: .immediate)
        isSpeakingLeft = false
        speechSynthesizer.speak(AVSpeechUtterance(string: textToSpeak))
        isSpeakingTranslation = true
    }

    func navigateFindMatch(delta: Int) {
        let count = findMatchCount
        guard count > 0 else { return }
        activeFindMatchIndex = (activeFindMatchIndex + delta + count) % count
    }

    func currentSearchKeyword() -> String {
        OCRTextProcessor.extractSearchKeyword(selectedText: selectedOCRText, fullText: ocrText)
    }

    func openBuiltInSearch(_ engine: BuiltInSearchEngine) {
        let query = currentSearchKeyword()
        guard let url = OCRTextProcessor.buildSearchURL(query: query, engine: engine) else {
            ToastHUD.shared.show(L10n.text("无可搜索关键词", "No search keyword selected", language: settings.language), systemImage: "magnifyingglass", palette: palette)
            return
        }
        NSWorkspace.shared.open(url)
    }

    func openCustomSearch(_ template: CustomSearchEngineTemplate) {
        let query = currentSearchKeyword()
        guard let url = OCRTextProcessor.buildSearchURL(query: query, customEngine: template) else {
            ToastHUD.shared.show(L10n.text("自定义搜索模板格式无效", "Invalid custom search URL template", language: settings.language), systemImage: "exclamationmark.triangle", palette: palette)
            return
        }
        NSWorkspace.shared.open(url)
    }

    func copyAllOCRText() {
        copyTextToSystemPasteboard(ocrText, showToast: true)
        Task {
            await coordinator.clipboardService.ingestCapturedText(ocrText, sourceAppName: AppConstants.appName)
            await refreshRecentClipboardItems()
        }
    }

    func restoreInitialOCRText() {
        guard !initialRawOCRText.isEmpty else { return }
        ocrText = initialRawOCRText
        isLineBreakMerged = false
        preMergeTextSnapshot = nil
        ToastHUD.shared.show(L10n.text("已还原初始识别原文", "Restored original OCR text", language: settings.language), systemImage: "arrow.uturn.backward", palette: palette)
    }

    func sendToRightTranslation() {
        setRightPaneVisible(true)
        rightMode = .translation
        triggerTranslation()
    }

    func sendToRightAIChat() {
        setRightPaneVisible(true)
        rightMode = .aiChat
        composerFocusTrigger += 1
        if composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            composerText = L10n.text(
                "请帮我梳理并解释左侧这段内容的核心信息。",
                "Please summarize and explain the key information from the text on the left.",
                language: settings.language
            )
        }
    }

    func exportOCRText(fileExtension: String, overrideMode: ExportSaveMode?) {
        let ext = fileExtension == "txt" ? "txt" : "md"
        let utType: UTType = ext == "txt" ? .plainText : (UTType(filenameExtension: "md") ?? .plainText)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let suggested = "ScreenMind-OCR-\(formatter.string(from: Date())).\(ext)"

        do {
            guard let targetURL = try coordinator.exportManager.resolveExportFileURL(
                category: .ocrText,
                suggestedFileName: suggested,
                allowedContentTypes: [utType],
                settings: settings,
                overrideMode: overrideMode
            ) else {
                return
            }
            try ocrText.write(to: targetURL, atomically: true, encoding: .utf8)
            ToastHUD.shared.show(
                L10n.text("已导出 \(targetURL.lastPathComponent)", "Exported \(targetURL.lastPathComponent)", language: settings.language),
                systemImage: "square.and.arrow.down",
                palette: palette
            )
        } catch {
            ToastHUD.shared.show(
                L10n.text("导出失败：\(error.localizedDescription)", "Export failed: \(error.localizedDescription)", language: settings.language),
                systemImage: "exclamationmark.triangle",
                palette: palette
            )
        }
    }

    func exportCapturedImage(overrideMode: ExportSaveMode?) {
        let lang = settings.language
        guard let pngData = capturedPNGData ?? capturedAsset?.pngData() else {
            ToastHUD.shared.show(
                L10n.text("当前无原始图片可导出", "No image available to export", language: lang),
                systemImage: "exclamationmark.triangle",
                palette: palette
            )
            return
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let suggested = "ScreenMind-Capture-\(formatter.string(from: Date())).png"

        do {
            guard let targetURL = try coordinator.exportManager.resolveExportFileURL(
                category: .screenshot,
                suggestedFileName: suggested,
                allowedContentTypes: [.png],
                settings: settings,
                overrideMode: overrideMode
            ) else {
                return
            }
            try pngData.write(to: targetURL, options: .atomic)
            ToastHUD.shared.show(
                L10n.text("已导出图片 \(targetURL.lastPathComponent)", "Exported image \(targetURL.lastPathComponent)", language: lang),
                systemImage: "photo.badge.arrow.down",
                palette: palette
            )
        } catch {
            ToastHUD.shared.show(
                L10n.text("图片导出失败：\(error.localizedDescription)", "Image export failed: \(error.localizedDescription)", language: lang),
                systemImage: "exclamationmark.triangle",
                palette: palette
            )
        }
    }

    // MARK: - VLM Visual Enhancement

    func runVLMVisualEnhance() {
        let lang = settings.language
        guard let pngData = capturedPNGData else {
            ToastHUD.shared.show(
                L10n.text("当前无原始截图可供 VLM 精校", "No source screenshot available for VLM enhancement", language: lang),
                systemImage: "photo",
                palette: palette
            )
            return
        }
        vlmGeneration &+= 1
        let runGen = vlmGeneration
        vlmTask?.cancel()
        ocrErrorBanner = nil
        isRunningVLMOCR = true
        let start = Date()

        let configuredVLM = settings.defaultVLMModelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let vlmModel: String
        if configuredVLM.isEmpty || (activeProviderKind != .openAICompatible && configuredVLM == AppSettings.defaultVLMModelNameForBuild) {
            vlmModel = activeModelName
        } else {
            vlmModel = configuredVLM
        }

        let config = currentProviderConfig(overrideModel: vlmModel)
        guard !config.modelName.isEmpty else {
            isRunningVLMOCR = false
            ocrErrorBanner = L10n.text(
                "请先在「偏好设置 → 大模型」配置支持视觉的多模态模型后再使用 AI 增强识别。",
                "Configure a vision-capable model in Settings → AI Models before using AI visual enhancement.",
                language: lang
            )
            return
        }

        let shouldStream = settings.enableAIStreaming
        vlmTask = Task { [weak self] in
            guard let self else { return }
            var accumulated = ""
            do {
                let stream = coordinator.aiService.streamVLMOCR(imagePNGData: pngData, config: config)
                for try await event in stream {
                    try Task.checkCancellation()
                    guard self.vlmGeneration == runGen else { return }
                    if case let .textDelta(delta) = event {
                        accumulated += delta
                        if shouldStream {
                            self.ocrText = accumulated
                        }
                    }
                }
                guard self.vlmGeneration == runGen else { return }
                if !shouldStream {
                    self.ocrText = accumulated
                }
                let elapsedMs = max(1, Int(Date().timeIntervalSince(start) * 1000))
                self.ocrEngineLabel = "VLM · \(vlmModel)"
                self.ocrDurationMs = elapsedMs
                self.textViewMode = .markdown
                self.isRunningVLMOCR = false
                if self.settings.autoCopyAfterOCR && !accumulated.isEmpty {
                    self.copyTextToSystemPasteboard(accumulated, showToast: false)
                    await self.coordinator.clipboardService.ingestCapturedText(accumulated, sourceAppName: AppConstants.appName)
                }
                ToastHUD.shared.show(
                    L10n.text("VLM 视觉增强识别完成", "VLM visual enhancement finished", language: lang),
                    systemImage: "sparkles",
                    palette: self.palette
                )
            } catch is CancellationError {
                if self.vlmGeneration == runGen {
                    self.isRunningVLMOCR = false
                }
            } catch {
                guard self.vlmGeneration == runGen else { return }
                self.isRunningVLMOCR = false
                self.ocrErrorBanner = error.localizedDescription
            }
        }
    }
}
