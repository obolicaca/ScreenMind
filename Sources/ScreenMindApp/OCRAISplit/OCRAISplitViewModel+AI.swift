import AIEngine
import AppKit
import AVFoundation
import Foundation
import ScreenMindCore
import ScreenMindStorage

extension OCRAISplitViewModel {
    func currentProviderConfig(overrideModel: String? = nil) -> AIProviderConfig {
        let model = (overrideModel ?? activeModelName).trimmingCharacters(in: .whitespacesAndNewlines)
        let baseURL = settings.resolvedBaseURL(for: activeProviderKind.rawValue)
        return AIProviderConfig(
            kind: activeProviderKind,
            baseURL: baseURL,
            modelName: model
        )
    }

    func switchProvider(_ kind: AIProviderKind) {
        coordinator.settingsStore.settings.switchActiveProvider(to: kind.rawValue)
        activeProviderKind = kind
        activeModelName = coordinator.settingsStore.settings.defaultAIModelName
        availableModelInfos = []
        Task {
            await refreshAvailableModelsSilently()
        }
    }

    func selectModel(_ model: String) {
        activeModelName = model
        coordinator.settingsStore.settings.defaultAIModelName = model
        coordinator.settingsStore.settings.providerDefaultModels[activeProviderKind.rawValue] = model
    }

    func refreshAvailableModelsSilently(allowInteractiveKeychainRead: Bool = false) async {
        let targetProvider = activeProviderKind
        let baseURL = settings.resolvedBaseURL(for: targetProvider.rawValue)
        guard !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || targetProvider != .openAICompatible else {
            return
        }
        modelRefreshGeneration &+= 1
        let runGen = modelRefreshGeneration
        isFetchingModels = true
        defer {
            if modelRefreshGeneration == runGen {
                isFetchingModels = false
            }
        }
        do {
            let infos = try await coordinator.aiService.fetchModelInfos(
                provider: targetProvider,
                baseURL: baseURL,
                allowInteractiveKeychainRead: allowInteractiveKeychainRead
            )
            guard modelRefreshGeneration == runGen, activeProviderKind == targetProvider else { return }
            if !infos.isEmpty {
                availableModelInfos = infos
                if activeModelName.isEmpty {
                    activeModelName = infos[0].id
                }
            }
        } catch {
            AppLogger.ai.debug("Model refresh skipped/failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func refreshMCPServers() async {
        do {
            mcpConfigs = try await coordinator.aiService.mcpManager.loadConfigs()
            mcpConnectionStates = await coordinator.aiService.mcpManager.allConnectionStates()
        } catch {
            AppLogger.ai.error("Failed loading MCP configs: \(error.localizedDescription, privacy: .public)")
        }
    }

    func toggleMCPServerForSession(_ serverName: String) {
        let lang = coordinator.settingsStore.settings.language
        if mcpEnabledServers.contains(serverName) {
            mcpEnabledServers.remove(serverName)
            Task { [weak self] in
                guard let self else { return }
                await self.coordinator.aiService.mcpManager.disconnect(serverName: serverName)
                self.mcpConnectionStates = await self.coordinator.aiService.mcpManager.allConnectionStates()
            }
        } else {
            mcpEnabledServers.insert(serverName)
            Task { [weak self] in
                guard let self else { return }
                do {
                    _ = try await self.coordinator.aiService.mcpManager.connect(serverName: serverName)
                    // If the user toggled this server back OFF while connect() was in-flight, immediately disconnect.
                    if !self.mcpEnabledServers.contains(serverName) {
                        await self.coordinator.aiService.mcpManager.disconnect(serverName: serverName)
                    }
                    self.mcpConnectionStates = await self.coordinator.aiService.mcpManager.allConnectionStates()
                } catch is CancellationError {
                    self.mcpConnectionStates = await self.coordinator.aiService.mcpManager.allConnectionStates()
                } catch {
                    self.mcpConnectionStates = await self.coordinator.aiService.mcpManager.allConnectionStates()
                    if self.mcpEnabledServers.contains(serverName) {
                        ToastHUD.shared.show(
                            L10n.text("MCP 连接失败：\(error.localizedDescription)", "MCP connection failed: \(error.localizedDescription)", language: lang),
                            systemImage: "exclamationmark.triangle",
                            palette: self.palette
                        )
                    }
                }
            }
        }
        coordinator.settingsStore.settings.enabledMCPServerNames = Array(mcpEnabledServers).sorted()
    }

    func authenticateMCPServerInBrowser(_ serverName: String) {
        let lang = coordinator.settingsStore.settings.language
        mcpConnectionStates[serverName] = .authenticating
        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.coordinator.aiService.mcpManager.authenticateServerInBrowser(
                    serverName: serverName,
                    openURL: { url in
                        await MainActor.run {
                            _ = NSWorkspace.shared.open(url)
                        }
                    }
                )
                self.mcpEnabledServers.insert(serverName)
                self.coordinator.settingsStore.settings.enabledMCPServerNames = Array(self.mcpEnabledServers).sorted()
                await self.refreshMCPServers()
                ToastHUD.shared.show(
                    L10n.text("「\(serverName)」身份验证成功", "\"\(serverName)\" authenticated", language: lang),
                    systemImage: "checkmark.circle",
                    palette: self.palette
                )
            } catch is CancellationError {
                await self.refreshMCPServers()
            } catch {
                await self.refreshMCPServers()
                ToastHUD.shared.show(
                    L10n.text("身份验证失败：\(error.localizedDescription)", "Authentication failed: \(error.localizedDescription)", language: lang),
                    systemImage: "exclamationmark.triangle",
                    palette: self.palette
                )
            }
        }
    }

    func refreshRecentClipboardItems() async {
        var snippets: [ClipboardReferenceSnippet] = []
        let lang = settings.language
        do {
            // Read exclusively from privacy-filtered ClipboardService storage and sort strictly newest-first by date
            let stored = try await coordinator.clipboardService.recentItems(limit: 40)
                .sorted { $0.firstCopiedAt > $1.firstCopiedAt }
                .prefix(15)
            for record in stored {
                let rawText = (record.textContent ?? record.ocrText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let isImage = record.isImageRecord
                let hasOCR = isImage && !(record.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)

                let preview: String
                let full: String
                if isImage {
                    if !rawText.isEmpty {
                        preview = String(rawText.replacingOccurrences(of: "\n", with: " ").prefix(84))
                        full = "[\(L10n.text("剪贴板图片 OCR", "Clipboard Image OCR", language: lang)) · \(record.metaSummary)]\n\(rawText)"
                    } else {
                        let fallbackTitle = L10n.text("图片截图 · \(record.metaSummary)", "Image · \(record.metaSummary)", language: lang)
                        preview = fallbackTitle
                        full = "[\(fallbackTitle)]"
                    }
                } else if record.contentType == "file" {
                    let path = rawText.isEmpty ? record.metaSummary : rawText
                    let fileName = URL(fileURLWithPath: path).lastPathComponent
                    preview = fileName.isEmpty ? path : fileName
                    full = "[\(L10n.text("剪贴板文件", "Clipboard File", language: lang)) · \(record.metaSummary)]\n\(path)"
                } else {
                    guard !rawText.isEmpty else { continue }
                    preview = String(rawText.replacingOccurrences(of: "\n", with: " ").prefix(84))
                    full = rawText
                }

                var thumbData: Data?
                if isImage, let path = record.thumbRelativePath ?? record.mediaRelativePath {
                    thumbData = try? await coordinator.clipboardService.loadMediaData(relativePath: path)
                }

                snippets.append(
                    ClipboardReferenceSnippet(
                        id: record.id,
                        sourceAppBundleID: record.sourceAppBundleID,
                        sourceAppName: record.sourceAppName.isEmpty
                            ? L10n.text("剪贴板", "Clipboard", language: lang)
                            : record.sourceAppName,
                        contentType: record.contentType,
                        previewText: preview,
                        fullText: full,
                        metaSummary: record.metaSummary,
                        thumbnailData: thumbData,
                        mediaRelativePath: record.mediaRelativePath,
                        isPinned: record.isPinned,
                        hasOCRText: hasOCR
                    )
                )
            }
        } catch {
            AppLogger.storage.error("Failed querying recent clipboard items: \(error.localizedDescription, privacy: .public)")
        }

        recentClipboardItems = snippets
    }

    func attachClipboardSnippet(_ snippet: ClipboardReferenceSnippet) {
        guard !inlineComposerReferences.contains(where: { $0.id == snippet.id }) else { return }
        let cleanedPreview = snippet.previewText.trimmingCharacters(in: .whitespacesAndNewlines)
        let chipTitle: String
        if snippet.isImage {
            chipTitle = cleanedPreview.isEmpty
                ? L10n.text("图片 · \(snippet.metaSummary)", "Image · \(snippet.metaSummary)", language: settings.language)
                : String(cleanedPreview.prefix(24))
        } else {
            chipTitle = cleanedPreview.isEmpty
                ? snippet.sourceAppName
                : String(cleanedPreview.prefix(28))
        }
        let ref = ComposerInlineReference(
            id: snippet.id,
            title: chipTitle,
            fullText: snippet.fullText,
            sourceAppBundleID: snippet.sourceAppBundleID,
            sourceAppName: snippet.sourceAppName,
            contentType: snippet.contentType,
            metaSummary: snippet.metaSummary,
            mediaRelativePath: snippet.mediaRelativePath,
            imagePNGData: nil
        )
        pendingInlineInsertion = ComposerInsertionRequest(reference: ref)

        // Preload full-resolution PNG data asynchronously for image clips so sending to a Vision model includes the actual image.
        if snippet.isImage, let mediaPath = snippet.mediaRelativePath {
            let refID = snippet.id
            Task { [weak self] in
                guard let self else { return }
                if let data = try? await self.coordinator.clipboardService.loadMediaData(relativePath: mediaPath) {
                    if let idx = self.inlineComposerReferences.firstIndex(where: { $0.id == refID }) {
                        self.inlineComposerReferences[idx].imagePNGData = data
                    }
                }
            }
        }
    }

    /// Attaches an image pasted directly via `⌘V` into the AI composer as an inline multimodal chip.
    func attachPastedImage(pngData: Data, pixelSize: CGSize, fileName: String?) {
        let lang = settings.language
        let w = Int(pixelSize.width)
        let h = Int(pixelSize.height)
        let meta = "\(w)×\(h)"
        let title: String
        if let fileName, !fileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            title = String(fileName.prefix(26))
        } else {
            title = L10n.text("图片 · \(meta)", "Image · \(meta)", language: lang)
        }
        let ref = ComposerInlineReference(
            title: title,
            fullText: "",
            sourceAppBundleID: nil,
            sourceAppName: L10n.text("剪贴板", "Clipboard", language: lang),
            contentType: "image",
            metaSummary: meta,
            mediaRelativePath: nil,
            imagePNGData: pngData
        )
        pendingInlineInsertion = ComposerInsertionRequest(reference: ref)
    }

    /// Opens the shared zoomable `ImagePreviewLightboxController` when clicking an inline image chip in the composer.
    func previewInlineImageReference(_ reference: ComposerInlineReference) {
        let resolved = inlineComposerReferences.first(where: { $0.id == reference.id }) ?? reference
        let title = resolved.title
        if let pngData = resolved.imagePNGData,
           let asset = coordinator.makeCapturedAsset(from: pngData, sourceTitle: title) {
            onRequestPreviewOriginalImage?(asset)
            return
        }
        if let mediaPath = resolved.mediaRelativePath {
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard let data = try? await self.coordinator.clipboardService.loadMediaData(relativePath: mediaPath),
                      let asset = self.coordinator.makeCapturedAsset(from: data, sourceTitle: title) else {
                    return
                }
                self.onRequestPreviewOriginalImage?(asset)
            }
        }
    }

    /// Loads any clipboard item (image / text / code / link / file) directly into the left OCR preview pane.
    func loadClipboardSnippetIntoLeftOCR(_ snippet: ClipboardReferenceSnippet) {
        let lang = settings.language
        if snippet.isImage, let mediaPath = snippet.mediaRelativePath {
            Task { [weak self] in
                guard let self else { return }
                guard let pngData = try? await self.coordinator.clipboardService.loadMediaData(relativePath: mediaPath),
                      let asset = self.coordinator.makeCapturedAsset(from: pngData, sourceTitle: snippet.sourceAppName) else {
                    ToastHUD.shared.show(
                        L10n.text("剪贴板原图加载失败", "Failed to load clipboard image", language: lang),
                        systemImage: "exclamationmark.triangle",
                        palette: self.palette
                    )
                    return
                }
                let record = try? await self.coordinator.clipboardService.fetchItem(id: snippet.id)
                let existingOCR = record?.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                self.capturedAsset = asset
                self.capturedPNGData = pngData
                self.showOriginalImageDrawer = true
                self.ocrErrorBanner = nil

                if !existingOCR.isEmpty {
                    self.initialRawOCRText = existingOCR
                    self.ocrText = existingOCR
                    self.isLineBreakMerged = false
                    self.textViewMode = .plainText
                    self.ocrEngineLabel = L10n.text("剪贴板 OCR", "Clipboard OCR", language: lang)
                    self.ocrDurationMs = 0
                } else {
                    self.initialRawOCRText = ""
                    self.ocrText = ""
                    await self.runLocalOCRForCurrentImage()
                }
            }
            return
        }

        // Text / Code / Link / File -> load directly into left OCR text workbench
        Task { [weak self] in
            guard let self else { return }
            let record = try? await self.coordinator.clipboardService.fetchItem(id: snippet.id)
            let rawText = record?.textContent ?? snippet.fullText
            self.capturedAsset = nil
            self.capturedPNGData = nil
            self.showOriginalImageDrawer = false
            self.ocrErrorBanner = nil
            self.initialRawOCRText = rawText
            self.ocrText = rawText
            self.isLineBreakMerged = false
            self.textViewMode = (snippet.contentType == "code") ? .code : .plainText
            self.ocrEngineLabel = L10n.text("剪贴板 · \(snippet.sourceAppName)", "Clipboard · \(snippet.sourceAppName)", language: lang)
            self.ocrDurationMs = 0
        }
    }

    func removeInlineReference(_ id: UUID) {
        inlineComposerReferences.removeAll { $0.id == id }
    }

    func sendQuickPrompt(_ prompt: AIPromptTemplate) {
        rightMode = .aiChat
        let body = prompt.localizedPromptBody(for: settings.language)
        if isStreamingChat {
            enqueueTask(prompt: body, references: [])
        } else {
            sendChatTurn(userPrompt: body, clipboardSnippets: [])
        }
    }

    func sendCurrentComposerMessage() {
        voiceSession.stopSilentlyWithoutRestoring()
        let rawPrompt = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        let refs = inlineComposerReferences
        let files = droppedTextFiles
        guard !rawPrompt.isEmpty || !refs.isEmpty || !files.isEmpty else { return }

        let prompt = rawPrompt.isEmpty
            ? L10n.text("请结合引用的内容进行分析说明。", "Please analyze and explain the referenced content.", language: settings.language)
            : rawPrompt

        let attachedImageData = refs.first(where: { $0.imagePNGData != nil })?.imagePNGData
        let attachedMediaPath = attachedImageData == nil
            ? refs.first(where: { $0.contentType == "image" && $0.mediaRelativePath != nil })?.mediaRelativePath
            : nil

        let fileSnippets = files.map { file -> String in
            let suffix = file.wasTruncated ? "\n[... truncated]" : ""
            return "[\(L10n.text("拖入文件", "Dropped File", language: settings.language)): \(file.fileName)]\n\(file.content)\(suffix)"
        }
        let allSnippets = refs.map(\.fullText) + fileSnippets

        composerText = ""
        inlineComposerReferences.removeAll()
        droppedTextFiles.removeAll()
        pendingInlineInsertion = nil
        smartAutoScroll.jumpToBottom()

        if isStreamingChat {
            enqueueTask(prompt: prompt, references: refs)
        } else if let attachedMediaPath {
            Task { [weak self] in
                guard let self else { return }
                let loaded = try? await self.coordinator.clipboardService.loadMediaData(relativePath: attachedMediaPath)
                self.sendChatTurn(
                    userPrompt: prompt,
                    clipboardSnippets: allSnippets,
                    attachedImagePNGData: loaded
                )
            }
        } else {
            sendChatTurn(
                userPrompt: prompt,
                clipboardSnippets: allSnippets,
                attachedImagePNGData: attachedImageData
            )
        }
    }

    // MARK: - Slash Commands, Drag-Drop & Session Helpers

    var slashCommandItems: [AISlashCommandItem] {
        let lang = settings.language
        return quickPrompts.map { prompt in
            let titleZH = prompt.localizedDisplayName(for: .zhHans)
            let titleEN = prompt.localizedDisplayName(for: .en)
            let key = titleEN
                .lowercased()
                .replacingOccurrences(of: " ", with: "-")
            return AISlashCommandItem(
                id: prompt.id.uuidString,
                slashKey: key,
                titleZH: titleZH,
                titleEN: titleEN,
                icon: prompt.icon,
                prompt: prompt.localizedPromptBody(for: lang),
                isCustom: !prompt.isBuiltin
            )
        }
    }

    func applySlashCommand(_ item: AISlashCommandItem, sendImmediately: Bool = false) {
        if sendImmediately {
            composerText = ""
            if isStreamingChat {
                enqueueTask(prompt: item.prompt, references: [])
            } else {
                sendChatTurn(userPrompt: item.prompt)
            }
        } else {
            composerText = item.prompt
            composerFocusTrigger &+= 1
        }
    }

    func handleDroppedFileURLs(_ urls: [URL]) {
        let lang = settings.language
        var addedCount = 0
        for url in urls {
            guard let payload = AIDroppedFileLoader.load(url: url) else { continue }
            switch payload {
            case let .image(fileName, data):
                if let image = NSImage(data: data),
                   let tiff = image.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff),
                   rep.pixelsWide > 0, rep.pixelsHigh > 0,
                   let pngData = rep.representation(using: .png, properties: [:]) {
                    attachPastedImage(
                        pngData: pngData,
                        pixelSize: CGSize(width: rep.pixelsWide, height: rep.pixelsHigh),
                        fileName: fileName
                    )
                    addedCount += 1
                }
            case let .textFile(fileName, content, wasTruncated):
                if !droppedTextFiles.contains(where: { $0.fileName == fileName }) {
                    droppedTextFiles.append(
                        AIDroppedFileAttachment(fileName: fileName, content: content, wasTruncated: wasTruncated)
                    )
                    addedCount += 1
                }
            }
        }
        if addedCount > 0 {
            composerFocusTrigger &+= 1
            ToastHUD.shared.show(
                L10n.text("已挂载 \(addedCount) 个文件", "Attached \(addedCount) file(s)", language: lang),
                systemImage: "paperclip",
                palette: palette
            )
        } else if !urls.isEmpty {
            ToastHUD.shared.show(
                L10n.text("仅支持拖入图片或常见文本/代码文件", "Only images and text/code files are supported", language: lang),
                systemImage: "exclamationmark.triangle",
                palette: palette
            )
        }
    }

    func removeDroppedTextFile(_ id: UUID) {
        droppedTextFiles.removeAll { $0.id == id }
    }

    func approvePendingToolForSession() {
        guard let pending = pendingApproval else { return }
        let key = "\(pending.request.serverName)::\(pending.request.toolName)"
        sessionApprovedMCPTools.insert(key)
        pendingApproval = nil
        pending.resolveOnce(true)
    }

    func togglePinConversation(_ conversation: AIConversationRecord) {
        if pinnedConversationIDs.contains(conversation.id) {
            pinnedConversationIDs.remove(conversation.id)
        } else {
            pinnedConversationIDs.insert(conversation.id)
        }
        UserDefaults.standard.set(
            pinnedConversationIDs.map(\.uuidString),
            forKey: Self.pinnedConversationsDefaultsKey
        )
    }

    func exportConversationMarkdown(_ conversation: AIConversationRecord) {
        let lang = settings.language
        Task { [weak self] in
            guard let self else { return }
            do {
                let stored = try await self.coordinator.storage.fetchMessages(conversationID: conversation.id)
                let items = stored.map { rec in
                    AIHistoryMessageExportItem(
                        role: AIMessageRole(rawValue: rec.role) ?? .assistant,
                        content: rec.content,
                        createdAt: rec.createdAt
                    )
                }
                let md = AIChatHistoryExporter.exportMarkdown(
                    title: conversation.title,
                    messages: items,
                    language: lang
                )
                let panel = NSSavePanel()
                panel.title = L10n.text("导出完整对话为 Markdown", "Export Conversation as Markdown", language: lang)
                let safeTitle = conversation.title
                    .replacingOccurrences(of: "/", with: "-")
                    .replacingOccurrences(of: ":", with: "-")
                    .prefix(36)
                panel.nameFieldStringValue = "ScreenMind-\(safeTitle).md"
                panel.allowedContentTypes = [.plainText]
                panel.canCreateDirectories = true
                if panel.runModal() == .OK, let url = panel.url {
                    try md.write(to: url, atomically: true, encoding: .utf8)
                    ToastHUD.shared.show(
                        L10n.text("已导出 \(url.lastPathComponent)", "Exported \(url.lastPathComponent)", language: lang),
                        systemImage: "arrow.down.doc.fill",
                        palette: self.palette
                    )
                }
            } catch {
                ToastHUD.shared.show(
                    L10n.text("导出失败：\(error.localizedDescription)", "Export failed: \(error.localizedDescription)", language: lang),
                    systemImage: "exclamationmark.triangle",
                    palette: self.palette
                )
            }
        }
    }

    func retryAssistantMessageWithModel(_ message: ChatDisplayMessage, modelID: String) {
        selectModel(modelID)
        retryAssistantMessage(message)
    }

    func enqueueTask(prompt: String, references: [ComposerInlineReference]) {
        guard let task = taskQueue.enqueue(
            prompt: prompt,
            clipboardSnippetTexts: references.map(\.fullText),
            attachmentCount: references.count
        ) else { return }
        if !references.isEmpty {
            queuedReferencesByTaskID[task.id] = references
        }
    }

    /// Interrupts any active AI turn (preserving partial output) and immediately steers the conversation
    /// with the chosen queued task, keeping all other queued items in order.
    func steerQueuedTask(id: UUID) {
        guard let task = taskQueue.steer(id: id) else { return }
        queuedReferencesByTaskID.removeValue(forKey: id)

        let wasStreaming = isStreamingChat
        if wasStreaming {
            freezeActiveStreamingAssistant(
                fallbackText: L10n.text("（已被引导指令切入）", "(Steered to follow-up instruction)", language: settings.language)
            )
            chatTurnGeneration &+= 1
            chatTask?.cancel()
            chatTask = nil
            cancelPendingApproval()
            isStreamingChat = false
            activeStatusHint = nil
        }

        sendChatTurn(
            userPrompt: task.prompt,
            clipboardSnippets: task.clipboardSnippetTexts,
            isSteering: wasStreaming
        )
    }

    /// Pops a queued task back into the composer (restoring any inline clipboard chips) for editing.
    func editQueuedTask(id: UUID) {
        guard let task = taskQueue.remove(id: id) else { return }
        let restoredRefs = queuedReferencesByTaskID.removeValue(forKey: id) ?? []
        let existing = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        composerText = existing.isEmpty ? task.prompt : "\(composerText)\n\(task.prompt)"
        for ref in restoredRefs where !inlineComposerReferences.contains(where: { $0.id == ref.id }) {
            inlineComposerReferences.append(ref)
        }
        composerFocusTrigger &+= 1
    }

    func removeQueuedTask(id: UUID) {
        _ = taskQueue.remove(id: id)
        queuedReferencesByTaskID.removeValue(forKey: id)
    }

    func clearQueuedTasks() {
        taskQueue.clear()
        queuedReferencesByTaskID.removeAll()
    }

    private func dequeueNextQueuedTask() -> QueuedAITask? {
        guard let next = taskQueue.dequeueNext() else { return nil }
        queuedReferencesByTaskID.removeValue(forKey: next.id)
        return next
    }

    private func freezeActiveStreamingAssistant(fallbackText: String) {
        guard let assistantID = activeStreamingAssistantID else { return }
        updateAssistantMessage(id: assistantID) { msg in
            msg.isStreaming = false
            if msg.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                msg.content = fallbackText
            }
        }
        activeStreamingAssistantID = nil
    }

    func sendChatTurn(
        userPrompt: String,
        clipboardSnippets: [String] = [],
        attachedImagePNGData: Data? = nil,
        isSteering: Bool = false
    ) {
        chatTurnGeneration &+= 1
        let runGen = chatTurnGeneration
        chatTask?.cancel()
        cancelPendingApproval()

        let config = currentProviderConfig()
        guard !config.modelName.isEmpty else {
            let lang = settings.language
            let hint: String
            #if DEBUG
            hint = L10n.text(
                "请先在右上角「偏好设置 → 大模型」配置默认模型（如 openai/gpt-4o）与 Base URL。",
                "Configure a default model (e.g. openai/gpt-4o) and Base URL in Settings → AI Models.",
                language: lang
            )
            #else
            hint = L10n.text(
                "请先在右上角「偏好设置 → 大模型」配置服务商、模型名称与 Keychain API Key。",
                "Configure an AI provider, model name, and Keychain API key in Settings → AI Models.",
                language: lang
            )
            #endif
            messages.append(ChatDisplayMessage(role: .user, content: userPrompt))
            messages.append(ChatDisplayMessage(role: .assistant, content: "", errorMessage: hint))
            isStreamingChat = false
            activeStatusHint = nil
            return
        }

        let userDisplay = ChatDisplayMessage(role: .user, content: userPrompt)
        let assistantID = UUID()
        activeStreamingAssistantID = assistantID
        messages.append(userDisplay)
        messages.append(ChatDisplayMessage(id: assistantID, role: .assistant, content: "", isStreaming: true))

        var historyForModel: [AIMessage] = messages
            .filter { $0.id != assistantID && ($0.role == .user || $0.role == .assistant) && !$0.content.isEmpty }
            .map { AIMessage(role: $0.role, content: $0.content) }
        if isSteering, let lastIdx = historyForModel.indices.last, historyForModel[lastIdx].role == .user {
            historyForModel[lastIdx] = AIMessage(
                role: .user,
                content: "【用户实时引导插话】请优先响应以下最新指令：\n\(userPrompt)"
            )
        }

        let screenshotPayload: Data? = includeScreenshotInContext ? capturedPNGData : nil
        let imagePayload: Data? = selectedModelSupportsVision ? (attachedImagePNGData ?? screenshotPayload) : nil
        let effectiveOCRText: String? = (includeOCRTextInContext && !ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            ? ocrText
            : nil
        let contextInput = AgentContextInput(
            ocrText: effectiveOCRText,
            imagePNGData: imagePayload,
            clipboardSnippets: clipboardSnippets,
            webSearchEnabled: webSearchEnabled,
            webSearchBackend: .builtInBrowser,
            searxngBaseURL: settings.searxngBaseURL,
            includeCitations: settings.includeSearchCitations,
            webSearchEngines: settings.webSearchEngines,
            verticalSearchEngines: settings.verticalSearchEngines,
            enableChineseVerticalSearchRouting: settings.enableChineseVerticalSearchRouting,
            enabledMCPServers: Array(mcpEnabledServers),
            confirmBeforeWriteMCPTool: settings.confirmBeforeWriteMCPTool,
            sessionSystemPrompt: sessionPersona.resolvedSystemInstruction(customPrompt: customSessionSystemPrompt)
        )

        let shouldStream = settings.enableAIStreaming
        let lang = settings.language
        isStreamingChat = true
        activeStatusHint = isSteering
            ? L10n.text("已切入引导指令，正在响应…", "Steering applied, generating…", language: lang)
            : (webSearchEnabled
                ? L10n.text("正在联网检索…", "Searching the web…", language: lang)
                : L10n.text("正在思考…", "Thinking…", language: lang))

        chatTask = Task { [weak self] in
            guard let self else { return }
            let conversationID = await self.ensurePersistedConversation(initialTitle: userPrompt, config: config)
            guard self.chatTurnGeneration == runGen, !Task.isCancelled else { return }
            await self.persistUserMessage(conversationID: conversationID, content: userPrompt, includeImage: self.messages.count <= 2)
            guard self.chatTurnGeneration == runGen, !Task.isCancelled else { return }

            for serverName in contextInput.enabledMCPServers {
                guard self.chatTurnGeneration == runGen else { return }
                let state = await self.coordinator.aiService.mcpManager.connectionState(for: serverName)
                if case .connected = state { continue }
                do {
                    _ = try await self.coordinator.aiService.mcpManager.connect(serverName: serverName)
                } catch {
                    AppLogger.ai.warning("Auto-connect MCP server \(serverName, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                }
            }
            guard self.chatTurnGeneration == runGen else { return }
            self.mcpConnectionStates = await self.coordinator.aiService.mcpManager.allConnectionStates()

            let approvalGate: ToolApprovalGate = { [weak self] request in
                guard let self else { return false }
                return await self.requestUserToolApproval(request)
            }

            let turnStartedAt = Date()
            var finalText = ""
            var finalReasoning = ""
            var finalCitations: [SearchCitation] = []
            var accumulatedUsage = AIResponseUsage(modelName: config.modelName)

            do {
                let stream = self.coordinator.aiService.runAgentChat(
                    config: config,
                    messages: historyForModel,
                    context: contextInput,
                    approvalGate: approvalGate
                )

                for try await event in stream {
                    try Task.checkCancellation()
                    guard self.chatTurnGeneration == runGen else { return }
                    self.applyAgentEvent(
                        event,
                        assistantID: assistantID,
                        confirmWrite: contextInput.confirmBeforeWriteMCPTool,
                        streamIncrementally: shouldStream,
                        finalText: &finalText,
                        finalReasoning: &finalReasoning,
                        finalCitations: &finalCitations,
                        accumulatedUsage: &accumulatedUsage
                    )
                }

                guard self.chatTurnGeneration == runGen else { return }
                let completedAt = Date()
                accumulatedUsage.durationSeconds = max(0.05, completedAt.timeIntervalSince(turnStartedAt))
                if accumulatedUsage.modelName.isEmpty {
                    accumulatedUsage.modelName = config.modelName
                }
                let finalUsage = accumulatedUsage
                self.updateAssistantMessage(id: assistantID) { msg in
                    msg.isStreaming = false
                    if let startedAt = msg.reasoningStartedAt, msg.reasoningDurationSeconds == nil {
                        msg.reasoningDurationSeconds = max(0.1, completedAt.timeIntervalSince(startedAt))
                    }
                    if !shouldStream {
                        msg.content = finalText
                        msg.reasoningContent = finalReasoning
                    } else if msg.content.isEmpty && !finalText.isEmpty {
                        msg.content = finalText
                    }
                    msg.citations = finalCitations
                    msg.usage = finalUsage
                    msg.completedAt = completedAt
                }
                self.activeStreamingAssistantID = nil

                await self.persistAssistantMessage(
                    conversationID: conversationID,
                    content: finalText,
                    reasoning: finalReasoning.isEmpty ? nil : finalReasoning,
                    citations: finalCitations
                )

                guard self.chatTurnGeneration == runGen else { return }
                if let nextTask = self.dequeueNextQueuedTask() {
                    self.sendChatTurn(
                        userPrompt: nextTask.prompt,
                        clipboardSnippets: nextTask.clipboardSnippetTexts
                    )
                } else {
                    self.isStreamingChat = false
                    self.activeStatusHint = nil
                }
            } catch is CancellationError {
                guard self.chatTurnGeneration == runGen else { return }
                self.updateAssistantMessage(id: assistantID) { msg in
                    msg.isStreaming = false
                    if msg.content.isEmpty {
                        msg.content = L10n.text("（已停止生成）", "(Generation stopped)", language: self.settings.language)
                    }
                }
                self.activeStreamingAssistantID = nil
                self.isStreamingChat = false
                self.activeStatusHint = nil
            } catch {
                guard self.chatTurnGeneration == runGen else { return }
                self.updateAssistantMessage(id: assistantID) { msg in
                    msg.isStreaming = false
                    msg.errorMessage = error.localizedDescription
                }
                self.activeStreamingAssistantID = nil
                self.isStreamingChat = false
                self.activeStatusHint = nil
            }
        }
    }

    private func applyAgentEvent(
        _ event: AgentEvent,
        assistantID: UUID,
        confirmWrite: Bool,
        streamIncrementally: Bool,
        finalText: inout String,
        finalReasoning: inout String,
        finalCitations: inout [SearchCitation],
        accumulatedUsage: inout AIResponseUsage
    ) {
        let lang = settings.language
        switch event {
        case .agentStart, .turnEnd:
            break
        case let .usage(incoming):
            if !incoming.modelName.isEmpty {
                accumulatedUsage.modelName = incoming.modelName
            }
            if let incIn = incoming.inputTokens {
                accumulatedUsage.inputTokens = (accumulatedUsage.inputTokens ?? 0) + incIn
            }
            if let incOut = incoming.outputTokens {
                accumulatedUsage.outputTokens = (accumulatedUsage.outputTokens ?? 0) + incOut
            }
            if let incCached = incoming.cachedInputTokens {
                accumulatedUsage.cachedInputTokens = (accumulatedUsage.cachedInputTokens ?? 0) + incCached
            }
            if let incWrite = incoming.cacheWriteTokens {
                accumulatedUsage.cacheWriteTokens = (accumulatedUsage.cacheWriteTokens ?? 0) + incWrite
            }
        case let .turnStart(turn):
            if turn > 1 {
                activeStatusHint = L10n.text("正在汇总工具结果（第 \(turn) 轮）…", "Synthesizing tool results (turn \(turn))…", language: lang)
            }
        case let .webSearchStart(_, backend):
            activeStatusHint = L10n.text("正在通过 \(backend.displayName) 检索…", "Searching via \(backend.displayName)…", language: lang)
        case let .webSearchCompleted(citations):
            finalCitations = citations
            updateAssistantMessage(id: assistantID) { $0.citations = citations }
            activeStatusHint = citations.isEmpty
                ? L10n.text("正在生成回答…", "Generating response…", language: lang)
                : L10n.text("已检索 \(citations.count) 条参考来源…", "Found \(citations.count) sources…", language: lang)
        case let .webSearchFailed(reason):
            activeStatusHint = L10n.text("联网搜索已跳过，正在由模型直接回答…", "Web search skipped, answering directly…", language: lang)
            ToastHUD.shared.show(
                L10n.text("联网搜索跳过：\(reason)", "Web search skipped: \(reason)", language: lang),
                systemImage: "globe",
                palette: palette
            )
        case let .reasoningDelta(delta):
            finalReasoning += delta
            activeStatusHint = L10n.text("模型深度思考中…", "Reasoning…", language: lang)
            if streamIncrementally {
                updateAssistantMessage(id: assistantID) { msg in
                    if msg.reasoningStartedAt == nil {
                        msg.reasoningStartedAt = Date()
                    }
                    msg.reasoningContent += delta
                }
            }
        case let .textDelta(delta):
            finalText += delta
            if streamIncrementally {
                activeStatusHint = nil
                updateAssistantMessage(id: assistantID) { msg in
                    if let startedAt = msg.reasoningStartedAt, msg.reasoningDurationSeconds == nil {
                        msg.reasoningDurationSeconds = max(0.1, Date().timeIntervalSince(startedAt))
                    }
                    msg.content += delta
                }
            } else {
                activeStatusHint = L10n.text("正在生成完整回答…", "Generating complete reply…", language: lang)
            }
        case let .replaceText(cleaned):
            finalText = cleaned
            updateAssistantMessage(id: assistantID) { msg in
                msg.content = cleaned
            }
        case let .toolCallRequested(serverName, toolCall, isMutating):
            activeStatusHint = L10n.text(
                "调用 MCP 工具：\(serverName)/\(toolCall.name)…",
                "Calling MCP tool: \(serverName)/\(toolCall.name)…",
                language: lang
            )
            updateAssistantMessage(id: assistantID) { msg in
                msg.toolCalls.append(
                    ChatDisplayToolCall(
                        id: toolCall.id,
                        serverName: serverName,
                        toolName: toolCall.name,
                        isMutating: isMutating,
                        status: isMutating && confirmWrite ? .awaitingApproval : .running,
                        argumentsJSON: toolCall.argumentsJSON,
                        startedAt: Date()
                    )
                )
            }
        case .toolApprovalRequired:
            activeStatusHint = L10n.text("等待用户确认写入类 MCP 工具…", "Awaiting approval for mutating MCP tool…", language: lang)
        case let .toolExecutionFinished(_, toolCallID, _, result):
            updateAssistantMessage(id: assistantID) { msg in
                if let idx = msg.toolCalls.firstIndex(where: { $0.id == toolCallID }) {
                    if result.isError && result.content.localizedCaseInsensitiveContains("denied") {
                        msg.toolCalls[idx].status = .denied
                    } else {
                        msg.toolCalls[idx].status = result.isError ? .failed : .completed
                    }
                    msg.toolCalls[idx].durationMs = max(1, Int(Date().timeIntervalSince(msg.toolCalls[idx].startedAt) * 1000))
                    msg.toolCalls[idx].resultSummary = String(result.content.prefix(160))
                    msg.toolCalls[idx].resultFullContent = result.content
                }
            }
        case let .agentEnd(endText, endReasoning, endCitations):
            if !endText.isEmpty { finalText = endText }
            if !endReasoning.isEmpty { finalReasoning = endReasoning }
            if !endCitations.isEmpty { finalCitations = endCitations }
        }
    }

    func stopStreamingChat() {
        chatTurnGeneration &+= 1
        chatTask?.cancel()
        chatTask = nil
        cancelPendingApproval()
        freezeActiveStreamingAssistant(
            fallbackText: L10n.text("（已停止生成）", "(Generation stopped)", language: settings.language)
        )
        isStreamingChat = false
        activeStatusHint = nil
    }

    func regenerateLastReply() {
        guard !isStreamingChat else { return }
        guard let lastUserIndex = messages.lastIndex(where: { $0.role == .user }) else { return }
        let lastUserPrompt = messages[lastUserIndex].content
        messages = Array(messages.prefix(lastUserIndex))
        sendChatTurn(userPrompt: lastUserPrompt)
    }

    // MARK: - Per-Message Actions (Plan A Action Bar)

    func copyMessagePlainText(_ message: ChatDisplayMessage) {
        let plain = message.role == .assistant
            ? MarkdownPlainTextStripper.strip(message.content)
            : message.content
        guard !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        coordinator.copyTextToPasteboardAndSave(plain, pinned: false)
        ToastHUD.shared.show(
            L10n.text("已复制纯文本", "Copied text", language: settings.language),
            systemImage: "doc.on.doc",
            palette: palette
        )
    }

    func copyMessageMarkdown(_ message: ChatDisplayMessage) {
        let text = message.content
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        coordinator.copyTextToPasteboardAndSave(text, pinned: false)
        ToastHUD.shared.show(
            L10n.text("已复制 Markdown", "Copied Markdown", language: settings.language),
            systemImage: "doc.richtext",
            palette: palette
        )
    }

    func pinMessageToSuperClipboard(_ message: ChatDisplayMessage) {
        let text = message.content
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        coordinator.copyTextToPasteboardAndSave(text, pinned: true, writeToSystemPasteboard: true)
        ToastHUD.shared.show(
            L10n.text("已置顶收藏", "Pinned to Clipboard", language: settings.language),
            systemImage: "bookmark.fill",
            palette: palette
        )
    }

    func quoteMessageIntoComposer(_ message: ChatDisplayMessage) {
        let clean = MarkdownPlainTextStripper.strip(message.content)
        guard !clean.isEmpty else { return }
        let singleLine = clean
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let roleTag = message.role == .user
            ? L10n.text("引用提问", "Quoted Prompt", language: settings.language)
            : L10n.text("引用回复", "Quoted Reply", language: settings.language)
        let preview = "\(roleTag)：\(String(singleLine.prefix(28)))"
        let ref = ComposerInlineReference(
            id: UUID(),
            title: preview,
            fullText: "[\(roleTag)]\n\(message.content)",
            sourceAppBundleID: AppConstants.bundleIdentifier,
            sourceAppName: AppConstants.appName,
            contentType: "text",
            metaSummary: roleTag
        )
        inlineComposerReferences.append(ref)
        composerFocusTrigger &+= 1
        ToastHUD.shared.show(
            L10n.text("已加入引用", "Quoted", language: settings.language),
            systemImage: "text.quote",
            palette: palette
        )
    }

    func toggleSpeakChatMessage(_ message: ChatDisplayMessage) {
        if speakingMessageID == message.id, speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .immediate)
            speakingMessageID = nil
            return
        }
        speechSynthesizer.stopSpeaking(at: .immediate)
        isSpeakingLeft = false
        isSpeakingTranslation = false

        let text = MarkdownPlainTextStripper.strip(message.content)
        guard !text.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        speakingMessageID = message.id
        speechSynthesizer.speak(utterance)
    }

    func retryAssistantMessage(_ message: ChatDisplayMessage) {
        if isStreamingChat {
            stopStreamingChat()
        }
        guard let targetIdx = messages.firstIndex(where: { $0.id == message.id }) else { return }
        guard let promptIdx = messages[..<targetIdx].lastIndex(where: { $0.role == .user }) else {
            regenerateLastReply()
            return
        }
        let prompt = messages[promptIdx].content
        messages = Array(messages.prefix(promptIdx))
        sendChatTurn(userPrompt: prompt)
    }

    func editAndResendUserMessage(_ message: ChatDisplayMessage) {
        if isStreamingChat {
            stopStreamingChat()
        }
        if let idx = messages.firstIndex(where: { $0.id == message.id }) {
            messages = Array(messages.prefix(idx))
        }
        composerText = message.content
        composerFocusTrigger &+= 1
    }

    func sendUserMessageToTranslation(_ message: ChatDisplayMessage) {
        let trimmed = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        ocrText = trimmed
        rightMode = .translation
        triggerTranslation()
    }

    func exportAssistantMessageMarkdown(_ message: ChatDisplayMessage) {
        let text = message.content
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let lang = settings.language
        let panel = NSSavePanel()
        panel.title = L10n.text("导出 AI 回复为 Markdown", "Export AI Reply as Markdown", language: lang)
        panel.nameFieldStringValue = "ScreenMind-Reply-\(Int(Date().timeIntervalSince1970)).md"
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
                ToastHUD.shared.show(
                    L10n.text("已导出 \(url.lastPathComponent)", "Exported \(url.lastPathComponent)", language: lang),
                    systemImage: "arrow.down.doc.fill",
                    palette: palette
                )
            } catch {
                ToastHUD.shared.show(
                    L10n.text("导出失败：\(error.localizedDescription)", "Export failed: \(error.localizedDescription)", language: lang),
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
            }
        }
    }

    func deleteChatMessage(_ message: ChatDisplayMessage) {
        if speakingMessageID == message.id {
            speechSynthesizer.stopSpeaking(at: .immediate)
            speakingMessageID = nil
        }
        messages.removeAll { $0.id == message.id }
    }

    func clearConversation() {
        stopStreamingChat()
        clearQueuedTasks()
        messages.removeAll()
        currentConversationID = nil
        inlineComposerReferences.removeAll()
        pendingInlineInsertion = nil
    }

    func copyLatestAssistantReply() {
        guard let latest = messages.last(where: { $0.role == .assistant && !$0.content.isEmpty }) else {
            ToastHUD.shared.show(
                L10n.text("暂无可复制的 AI 回答", "No AI response to copy yet", language: settings.language),
                systemImage: "doc.on.doc",
                palette: palette
            )
            return
        }
        copyTextToSystemPasteboard(latest.content, showToast: true)
    }

    func loadSavedConversation(_ conversation: AIConversationRecord) {
        stopStreamingChat()
        clearQueuedTasks()
        currentConversationID = conversation.id
        conversationLoadGeneration &+= 1
        let loadGen = conversationLoadGeneration
        let targetID = conversation.id
        Task { [weak self] in
            guard let self else { return }
            do {
                let stored = try await self.coordinator.storage.fetchMessages(conversationID: targetID)
                guard self.conversationLoadGeneration == loadGen, self.currentConversationID == targetID else { return }
                self.messages = stored.map { rec in
                    let role = AIMessageRole(rawValue: rec.role) ?? .assistant
                    let citations = rec.citations.map {
                        SearchCitation(index: $0.index, title: $0.title, url: $0.url, snippet: $0.snippet)
                    }
                    return ChatDisplayMessage(
                        id: rec.id,
                        role: role,
                        content: rec.content,
                        reasoningContent: rec.reasoningContent ?? "",
                        citations: citations,
                        isStreaming: false,
                        createdAt: rec.createdAt
                    )
                }
            } catch {
                guard self.conversationLoadGeneration == loadGen else { return }
                AppLogger.storage.error("Failed loading conversation messages: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show(
                    L10n.text("读取历史会话失败：\(error.localizedDescription)", "Failed to load conversation: \(error.localizedDescription)", language: self.settings.language),
                    systemImage: "exclamationmark.triangle",
                    palette: self.palette
                )
            }
        }
    }

    func deleteSavedConversation(_ conversation: AIConversationRecord) {
        Task {
            do {
                try await coordinator.storage.deleteConversation(id: conversation.id)
                if currentConversationID == conversation.id { clearConversation() }
                conversations = try await coordinator.storage.listConversations(limit: 30)
            } catch {
                AppLogger.storage.error("Failed deleting conversation: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show(
                    L10n.text("删除历史会话失败：\(error.localizedDescription)", "Failed deleting conversation: \(error.localizedDescription)", language: settings.language),
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
            }
        }
    }

    func upsertQuickPrompt(_ prompt: AIPromptTemplate) {
        Task {
            do {
                try await coordinator.storage.upsertPrompt(prompt)
                quickPrompts = try await coordinator.storage.listPrompts()
            } catch {
                AppLogger.storage.error("Failed saving quick prompt: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show(
                    L10n.text("保存快捷指令失败：\(error.localizedDescription)", "Failed saving prompt: \(error.localizedDescription)", language: settings.language),
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
            }
        }
    }

    func deleteQuickPrompt(_ prompt: AIPromptTemplate) {
        Task {
            do {
                try await coordinator.storage.deletePrompt(id: prompt.id)
                quickPrompts = try await coordinator.storage.listPrompts()
            } catch {
                AppLogger.storage.error("Failed deleting quick prompt: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show(
                    L10n.text("删除快捷指令失败：\(error.localizedDescription)", "Failed deleting prompt: \(error.localizedDescription)", language: settings.language),
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
            }
        }
    }

    // MARK: - Right Translation Actions

    func swapTranslationLanguages() {
        let swapped = TranslationService.swappedLanguages(
            source: translationSourceLanguage,
            target: translationTargetLanguage
        )
        translationSourceLanguage = swapped.source
        translationTargetLanguage = swapped.target
        coordinator.settingsStore.settings.defaultTranslateSourceLanguage = swapped.source
        coordinator.settingsStore.settings.defaultTranslateTarget = swapped.target
    }

    func triggerTranslation() {
        let lang = settings.language
        let source = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else {
            translationError = L10n.text("左侧暂无可翻译原文。", "No source text available to translate.", language: lang)
            return
        }
        translationGeneration &+= 1
        let runGen = translationGeneration
        translationTask?.cancel()
        translationError = nil
        translatedText = ""
        isTranslating = true

        let config = currentProviderConfig()
        guard !config.modelName.isEmpty else {
            isTranslating = false
            translationError = L10n.text(
                "请先在「偏好设置 → 大模型」配置默认模型与 Base URL。",
                "Configure a default model and Base URL in Settings → AI Models.",
                language: lang
            )
            return
        }

        let effectiveStyle: TranslationStyle = (translationEngine == .fastLite) ? .technical : translationStyle
        let srcLang = translationSourceLanguage
        let dstLang = translationTargetLanguage
        let shouldStream = settings.enableAIStreaming

        translationTask = Task { [weak self] in
            guard let self else { return }
            var accumulated = ""
            do {
                let stream = self.coordinator.aiService.streamTranslate(
                    text: source,
                    sourceLanguage: srcLang,
                    targetLanguage: dstLang,
                    style: effectiveStyle,
                    config: config
                )
                for try await event in stream {
                    try Task.checkCancellation()
                    guard self.translationGeneration == runGen else { return }
                    if case let .textDelta(delta) = event {
                        accumulated += delta
                        if shouldStream {
                            self.translatedText = accumulated
                        }
                    }
                }
                guard self.translationGeneration == runGen else { return }
                if !shouldStream {
                    self.translatedText = accumulated
                }
                self.isTranslating = false
            } catch is CancellationError {
                if self.translationGeneration == runGen {
                    self.isTranslating = false
                }
            } catch {
                guard self.translationGeneration == runGen else { return }
                self.isTranslating = false
                self.translationError = error.localizedDescription
            }
        }
    }

    func stopTranslation() {
        translationGeneration &+= 1
        translationTask?.cancel()
        translationTask = nil
        isTranslating = false
    }

    func copyTranslation() {
        guard !translatedText.isEmpty else { return }
        copyTextToSystemPasteboard(translatedText, showToast: true)
    }

    // MARK: - Persistence & Approval Helpers

    private func requestUserToolApproval(_ request: MCPToolApprovalRequest) async -> Bool {
        if Task.isCancelled { return false }
        let toolKey = "\(request.serverName)::\(request.toolName)"
        if sessionApprovedMCPTools.contains(toolKey) {
            return true
        }
        cancelPendingApproval()
        return await withCheckedContinuation { continuation in
            self.pendingApproval = PendingMCPApproval(request: request) { [weak self] allowed in
                self?.pendingApproval = nil
                continuation.resume(returning: allowed)
            }
        }
    }

    private func updateAssistantMessage(id: UUID, mutate: (inout ChatDisplayMessage) -> Void) {
        if let idx = messages.firstIndex(where: { $0.id == id }) {
            mutate(&messages[idx])
        }
    }

    private func ensurePersistedConversation(initialTitle: String, config: AIProviderConfig) async -> UUID {
        if let existing = currentConversationID { return existing }
        let title = String(initialTitle.replacingOccurrences(of: "\n", with: " ").prefix(42))
        let record = AIConversationRecord(
            title: title.isEmpty ? L10n.text("新对话", "New Conversation", language: settings.language) : title,
            providerID: config.kind.rawValue,
            modelName: config.modelName
        )
        currentConversationID = record.id
        do {
            try await coordinator.storage.createConversation(record)
            conversations = try await coordinator.storage.listConversations(limit: 30)
        } catch {
            AppLogger.storage.error("Failed creating AI conversation: \(error.localizedDescription, privacy: .public)")
        }
        return record.id
    }

    private func persistUserMessage(conversationID: UUID, content: String, includeImage: Bool) async {
        var attachments: [AIMessageAttachmentMetadata] = []
        if includeImage, let png = capturedPNGData {
            do {
                let relPath = try await coordinator.storage.saveAIMediaImage(pngData: png)
                attachments.append(
                    AIMessageAttachmentMetadata(
                        kind: "image",
                        mediaRelativePath: relPath,
                        label: capturedAsset?.sourceTitle ?? L10n.text("截图", "Screenshot", language: settings.language)
                    )
                )
            } catch {
                AppLogger.storage.error("Failed saving AI attachment image: \(error.localizedDescription, privacy: .public)")
            }
        }
        let rec = AIMessageRecord(
            conversationID: conversationID,
            role: "user",
            content: content,
            attachments: attachments
        )
        do {
            try await coordinator.storage.appendMessage(rec)
        } catch {
            AppLogger.storage.error("Failed persisting user AI message: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func persistAssistantMessage(
        conversationID: UUID,
        content: String,
        reasoning: String?,
        citations: [SearchCitation]
    ) async {
        let citationRecords = citations.map {
            AICitationRecord(index: $0.index, title: $0.title, url: $0.url, snippet: $0.snippet)
        }
        let rec = AIMessageRecord(
            conversationID: conversationID,
            role: "assistant",
            content: content,
            reasoningContent: reasoning,
            citations: citationRecords
        )
        do {
            try await coordinator.storage.appendMessage(rec)
            conversations = try await coordinator.storage.listConversations(limit: 30)
        } catch {
            AppLogger.storage.error("Failed persisting assistant AI message: \(error.localizedDescription, privacy: .public)")
        }
    }
}
