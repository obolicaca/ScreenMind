import AppKit
import CaptureEngine
import ClipboardEngine
import Foundation
import ScreenMindCore
import ScreenMindStorage
import SwiftUI
import UniformTypeIdentifiers

enum ClipboardExportFormat: Sendable {
    case imagePNG
    case imageJPEG
    case ocrMarkdown
    case ocrPlainText
    case textMarkdown
    case textPlainText
    case fileCopy
}

enum SuperClipboardImageTab: String, CaseIterable, Identifiable {
    case original
    case ocrText

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: "原图"
        case .ocrText: "图内 OCR 文字"
        }
    }
}

/// `@MainActor` view model powering the Super Clipboard `480pt <-> 960pt` window (`Sub-PRD 04`).
@MainActor
final class SuperClipboardViewModel: ObservableObject {
    unowned let coordinator: AppCoordinator

    @Published var items: [ClipboardRecord] = []
    @Published var selectedID: UUID?
    @Published var multiSelectedIDs: Set<UUID> = []
    @Published var isMultiSelectMode: Bool = false
    @Published var searchQuery: String = "" {
        didSet {
            if oldValue != searchQuery {
                scheduleReload()
            }
        }
    }
    @Published var activeFilter: ClipboardFilterKind = .all {
        didSet {
            if oldValue != activeFilter {
                scheduleReload()
            }
        }
    }
    @Published var sortOrder: ClipboardSortOrder = .addedTime {
        didSet {
            if coordinator.settingsStore.settings.clipboardSortOrder != sortOrder {
                coordinator.settingsStore.settings.clipboardSortOrder = sortOrder
            }
        }
    }
    @Published var isDetailExpanded: Bool = false
    @Published var isWindowPinned: Bool = false
    @Published var copiedFlashItemID: UUID?
    @Published var copiedFlashWasPasted: Bool = false
    @Published var imageDetailTab: SuperClipboardImageTab = .original
    @Published var selectedFullImage: NSImage?
    @Published var selectedFullImageData: Data?
    @Published var isLoading: Bool = false

    var isPanelVisible: Bool = false {
        didSet {
            if isPanelVisible && needsReloadOnAppear {
                needsReloadOnAppear = false
                reloadNow()
            }
        }
    }
    private var needsReloadOnAppear: Bool = false

    private var thumbnailCache: [String: NSImage] = [:]
    private var appIconCache: [String: NSImage] = [:]
    private var reloadTask: Task<Void, Never>?
    private var streamTask: Task<Void, Never>?
    private var copiedFlashTask: Task<Void, Never>?
    private var loadFullImageTask: Task<Void, Never>?
    private var lastSingleClickStamp: (id: UUID, at: Date)?

    var onDetailExpansionChanged: ((Bool) -> Void)?
    var onWindowPinChanged: ((Bool) -> Void)?
    var onRequestOpenSettingsClipboard: (() -> Void)?
    var onRequestPinImage: ((ClipboardRecord, Data) -> Void)?
    var onRequestOCRorTranslate: ((ClipboardRecord, Data?) -> Void)?
    var onRequestSendToAI: ((MergedClipboardAIContext, Data?) -> Void)?
    var onRequestPreviewFullImage: ((ClipboardRecord) -> Void)?
    var onHideWindowForPaste: (@MainActor @Sendable () -> Void)?
    var onReactivatePreviousAppForPaste: (@Sendable () async -> Void)?

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.isDetailExpanded = coordinator.settingsStore.settings.clipboardInitialLayout == .splitPreview
        self.sortOrder = coordinator.settingsStore.settings.clipboardSortOrder
        startObservingClipboardChanges()
    }

    deinit {
        streamTask?.cancel()
        reloadTask?.cancel()
        copiedFlashTask?.cancel()
        loadFullImageTask?.cancel()
    }

    var settings: AppSettings { coordinator.settingsStore.settings }
    var palette: ThemePalette { settings.resolvedPalette }
    private func isRecordOrderedBefore(_ lhs: ClipboardRecord, _ rhs: ClipboardRecord) -> Bool {
        switch sortOrder {
        case .addedTime:
            return lhs.firstCopiedAt > rhs.firstCopiedAt
        case .recentUsed:
            if lhs.lastCopiedAt != rhs.lastCopiedAt {
                return lhs.lastCopiedAt > rhs.lastCopiedAt
            }
            return lhs.firstCopiedAt > rhs.firstCopiedAt
        }
    }

    var pinnedItems: [ClipboardRecord] {
        items.filter(\.isPinned).sorted(by: isRecordOrderedBefore)
    }
    var regularItems: [ClipboardRecord] {
        items.filter { !$0.isPinned }.sorted(by: isRecordOrderedBefore)
    }
    /// Ordered by either initial addition time (`firstCopiedAt`) or live usage time (`lastCopiedAt`).
    var orderedItems: [ClipboardRecord] {
        items.sorted(by: isRecordOrderedBefore)
    }

    var selectedRecord: ClipboardRecord? {
        guard let selectedID else { return orderedItems.first }
        return items.first(where: { $0.id == selectedID }) ?? orderedItems.first
    }

    var allVisibleSelected: Bool {
        !items.isEmpty && items.allSatisfy { multiSelectedIDs.contains($0.id) }
    }

    // MARK: - Lifecycle & Live Sync

    func prepareForPresentation(resetInitialLayout: Bool) {
        if resetInitialLayout {
            let shouldExpand = settings.clipboardInitialLayout == .splitPreview
            if isDetailExpanded != shouldExpand {
                isDetailExpanded = shouldExpand
            }
        }
        isPanelVisible = true
        needsReloadOnAppear = false
        reloadNow()
    }

    func reloadNow() {
        reloadTask?.cancel()
        let query = searchQuery
        let filter = activeFilter
        reloadTask = Task { [weak self] in
            guard let self else { return }
            self.isLoading = self.items.isEmpty
            do {
                let fetched = try await self.coordinator.clipboardService.search(
                    query: query,
                    filter: filter,
                    limit: 250
                )
                guard !Task.isCancelled else { return }
                self.items = fetched
                self.isLoading = false
                self.reconcileSelection()
                self.preloadThumbnails(for: fetched)
                self.loadSelectedFullImageIfNeeded()
            } catch {
                self.isLoading = false
                AppLogger.clipboard.error("SuperClipboard search failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func scheduleReload() {
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 25_000_000)
            guard !Task.isCancelled else { return }
            self?.reloadNow()
        }
    }

    private func startObservingClipboardChanges() {
        streamTask?.cancel()
        let service = coordinator.clipboardService
        streamTask = Task { [weak self] in
            let stream = await service.changesStream()
            for await event in stream {
                if Task.isCancelled { break }
                guard let self else { break }
                await self.handleClipboardEvent(event)
            }
        }
    }

    private func handleClipboardEvent(_ event: ClipboardChangeEvent) async {
        guard isPanelVisible else {
            needsReloadOnAppear = true
            return
        }
        switch event {
        case let .copyUsed(id):
            // Refresh copyCount & lastCopiedAt IN-PLACE without teleporting the row under the user's cursor!
            do {
                if let updated = try await coordinator.clipboardService.fetchItem(id: id) {
                    replaceRecordInPlace(updated)
                }
            } catch {
                AppLogger.clipboard.error("Failed refreshing copy-used item: \(error.localizedDescription, privacy: .public)")
            }
        case .upserted, .ocrUpdated, .updated, .deleted, .cleared, .pruned:
            reloadNow()
        }
    }

    private func reconcileSelection() {
        let validIDs = Set(items.map(\.id))
        multiSelectedIDs = multiSelectedIDs.intersection(validIDs)
        if let current = selectedID, validIDs.contains(current) {
            return
        }
        selectedID = orderedItems.first?.id
    }

    // MARK: - Window Toggles

    func setDetailExpanded(_ expanded: Bool) {
        guard isDetailExpanded != expanded else { return }
        isDetailExpanded = expanded
        onDetailExpansionChanged?(expanded)
        if expanded {
            loadSelectedFullImageIfNeeded()
        }
    }

    func toggleDetailExpanded() {
        setDetailExpanded(!isDetailExpanded)
    }

    func toggleWindowPinned() {
        isWindowPinned.toggle()
        onWindowPinChanged?(isWindowPinned)
    }

    // MARK: - Selection & Row Interactions

    func selectItem(_ item: ClipboardRecord) {
        if selectedID != item.id {
            selectedID = item.id
            imageDetailTab = .original
            loadSelectedFullImageIfNeeded()
        }
    }

    func moveSelection(delta: Int) {
        let list = orderedItems
        guard !list.isEmpty else { return }
        if let currentID = selectedID,
           let idx = list.firstIndex(where: { $0.id == currentID }) {
            let nextIdx = min(max(0, idx + delta), list.count - 1)
            selectItem(list[nextIdx])
        } else if let first = list.first {
            selectItem(first)
        }
    }

    func toggleMultiSelect(_ itemID: UUID) {
        if multiSelectedIDs.contains(itemID) {
            multiSelectedIDs.remove(itemID)
        } else {
            multiSelectedIDs.insert(itemID)
        }
    }

    func handleMultiSelectClearButton() {
        if !multiSelectedIDs.isEmpty {
            deleteMultiSelected()
            isMultiSelectMode = false
        } else {
            isMultiSelectMode.toggle()
        }
    }

    func toggleSelectAll() {
        if allVisibleSelected {
            multiSelectedIDs.removeAll()
            isMultiSelectMode = false
        } else {
            multiSelectedIDs = Set(items.map(\.id))
            isMultiSelectMode = !items.isEmpty
        }
    }

    func handleRowSingleClick(_ item: ClipboardRecord, commandHeld: Bool) {
        if commandHeld || isMultiSelectMode {
            toggleMultiSelect(item.id)
            selectItem(item)
            return
        }
        let now = Date()
        if let prev = lastSingleClickStamp, prev.id == item.id, now.timeIntervalSince(prev.at) < 0.35 {
            lastSingleClickStamp = nil
            return
        }
        lastSingleClickStamp = (item.id, now)
        selectItem(item)
        if settings.clipboardSingleClickCopies {
            pasteItem(item, plainTextOnly: false)
        }
    }

    func handleRowDoubleClick(_ item: ClipboardRecord) {
        lastSingleClickStamp = nil
        selectItem(item)
        if !isDetailExpanded {
            setDetailExpanded(true)
        } else {
            pasteItem(item, plainTextOnly: false)
        }
    }

    func triggerPinnedQuickShortcut() {
        guard let firstPinned = pinnedItems.first else { return }
        selectItem(firstPinned)
        pasteItem(firstPinned, plainTextOnly: false)
    }

    func triggerRegularQuickShortcut(oneBasedIndex: Int) {
        let idx = oneBasedIndex - 1
        let list = orderedItems
        guard idx >= 0, idx < list.count else { return }
        let target = list[idx]
        selectItem(target)
        pasteItem(target, plainTextOnly: false)
    }

    // MARK: - Copy, Auto-Paste, Pin & Delete

    func copyItem(_ item: ClipboardRecord, plainTextOnly: Bool) {
        Task { [weak self] in
            guard let self else { return }
            do {
                if let updated = try await self.coordinator.clipboardService.copyItem(
                    itemID: item.id,
                    plainTextOnly: plainTextOnly
                ) {
                    self.replaceRecordInPlace(updated)
                }
                self.flashCopiedFeedback(for: item.id)
            } catch {
                AppLogger.clipboard.error("Copy item failed: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show(
                    L10n.text("复制失败：\(error.localizedDescription)", "Copy failed: \(error.localizedDescription)", language: self.settings.language),
                    systemImage: "exclamationmark.triangle",
                    palette: self.palette
                )
            }
        }
    }

    func copyOCRText(of item: ClipboardRecord) {
        guard let text = item.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
        Task { [weak self] in
            guard let self else { return }
            await self.coordinator.clipboardService.copyTextMarkedInternal(text)
            ToastHUD.shared.show(
                L10n.text("已复制图内 OCR 全文", "Copied image OCR text", language: self.settings.language),
                systemImage: "doc.on.doc",
                palette: self.palette
            )
        }
    }

    func pasteSelected(plainTextOnly: Bool) {
        guard let item = selectedRecord else { return }
        pasteItem(item, plainTextOnly: plainTextOnly)
    }

    func pasteItem(_ item: ClipboardRecord, plainTextOnly: Bool) {
        let hideWindow = onHideWindowForPaste
        let reactivatePrev = onReactivatePreviousAppForPaste
        let palette = self.palette
        let keepPinnedOpen = self.isWindowPinned

        Task { [weak self] in
            guard let self else { return }
            do {
                let outcome = try await self.coordinator.clipboardService.pasteItem(
                    itemID: item.id,
                    plainTextOnly: plainTextOnly,
                    beforeKeyPress: {
                        await MainActor.run {
                            if !keepPinnedOpen {
                                hideWindow?()
                            }
                        }
                        await reactivatePrev?()
                    }
                )
                if let updated = outcome.updatedRecord {
                    self.replaceRecordInPlace(updated)
                }
                switch outcome.result {
                case .pasted:
                    self.flashCopiedFeedback(for: item.id, pasted: true)
                case .copiedFallbackRequiresAccessibility:
                    self.flashCopiedFeedback(for: item.id, pasted: false)
                    ToastHUD.shared.show(
                        L10n.text(
                            "已复制到剪贴板，请按 ⌘V 粘贴（授予辅助功能权限可直贴）",
                            "Copied to clipboard — press ⌘V to paste (grant Accessibility for auto-paste)",
                            language: self.settings.language
                        ),
                        systemImage: "doc.on.doc",
                        palette: palette
                    )
                }
            } catch {
                AppLogger.clipboard.error("Auto-paste failed: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show(
                    L10n.text("粘贴失败：\(error.localizedDescription)", "Paste failed: \(error.localizedDescription)", language: self.settings.language),
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
            }
        }
    }

    func togglePin(_ item: ClipboardRecord) {
        Task { [weak self] in
            guard let self else { return }
            do {
                if let updated = try await self.coordinator.clipboardService.togglePin(itemID: item.id) {
                    self.replaceRecordInPlace(updated)
                }
                self.reloadNow()
            } catch {
                AppLogger.clipboard.error("Toggle pin failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func deleteItems(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.coordinator.clipboardService.delete(ids: ids)
                self.multiSelectedIDs.subtract(ids)
                self.reloadNow()
                ToastHUD.shared.show(
                    L10n.text("已删除 \(ids.count) 条剪贴板记录", "Deleted \(ids.count) clipboard item(s)", language: self.settings.language),
                    systemImage: "trash",
                    palette: self.palette
                )
            } catch {
                AppLogger.clipboard.error("Delete clipboard items failed: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show(
                    L10n.text("删除失败：\(error.localizedDescription)", "Delete failed: \(error.localizedDescription)", language: self.settings.language),
                    systemImage: "exclamationmark.triangle",
                    palette: self.palette
                )
            }
        }
    }

    func deleteMultiSelected() {
        deleteItems(Array(multiSelectedIDs))
    }

    func clearHistory(includePinned: Bool) {
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.coordinator.clipboardService.clear(includePinned: includePinned)
                self.multiSelectedIDs.removeAll()
                self.isMultiSelectMode = false
                self.reloadNow()
                let lang = self.settings.language
                ToastHUD.shared.show(
                    includePinned
                        ? L10n.text("已彻底清空全部剪贴板历史", "Erased all clipboard history", language: lang)
                        : L10n.text("已清空非置顶记录（保留置顶收藏）", "Cleared unpinned history (kept pinned)", language: lang),
                    systemImage: "trash",
                    palette: self.palette
                )
            } catch {
                AppLogger.clipboard.error("Clear clipboard failed: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show(
                    L10n.text("清空失败：\(error.localizedDescription)", "Clear failed: \(error.localizedDescription)", language: self.settings.language),
                    systemImage: "exclamationmark.triangle",
                    palette: self.palette
                )
            }
        }
    }

    // MARK: - Cross-Module Handoffs

    func sendSelectedToPin() {
        guard let item = selectedRecord, item.isImageRecord else { return }
        Task { [weak self] in
            guard let self else { return }
            let lang = self.settings.language
            guard let path = item.mediaRelativePath else {
                ToastHUD.shared.show(
                    L10n.text("无法读取原图文件，无法贴图", "Original image file unavailable", language: lang),
                    systemImage: "exclamationmark.triangle",
                    palette: self.palette
                )
                return
            }
            do {
                let data = try await self.coordinator.clipboardService.loadMediaData(relativePath: path)
                self.onRequestPinImage?(item, data)
            } catch {
                AppLogger.clipboard.error("Failed loading image for Pin: \(error.localizedDescription, privacy: .public)")
                ToastHUD.shared.show(
                    L10n.text("无法读取原图文件，无法贴图", "Original image file unavailable", language: lang),
                    systemImage: "exclamationmark.triangle",
                    palette: self.palette
                )
            }
        }
    }

    func sendSelectedToOCRorTranslate() {
        guard let item = selectedRecord else { return }
        Task { [weak self] in
            guard let self else { return }
            var data: Data?
            if item.isImageRecord, let path = item.mediaRelativePath {
                do {
                    data = try await self.coordinator.clipboardService.loadMediaData(relativePath: path)
                } catch {
                    AppLogger.clipboard.error("Failed loading image for OCR/Translate: \(error.localizedDescription, privacy: .public)")
                }
            }
            self.onRequestOCRorTranslate?(item, data)
        }
    }

    func sendSelectionToAI() {
        let targets: [ClipboardRecord]
        if !multiSelectedIDs.isEmpty {
            targets = orderedItems.filter { multiSelectedIDs.contains($0.id) }
        } else if let current = selectedRecord {
            targets = [current]
        } else {
            return
        }

        let context = ClipboardAIContextBuilder.build(from: targets)
        Task { [weak self] in
            guard let self else { return }
            var imageData: Data?
            if let imgRec = context.primaryImageRecord, let path = imgRec.mediaRelativePath {
                do {
                    imageData = try await self.coordinator.clipboardService.loadMediaData(relativePath: path)
                } catch {
                    AppLogger.clipboard.error("Failed loading image for AI context: \(error.localizedDescription, privacy: .public)")
                }
            }
            self.onRequestSendToAI?(context, imageData)
        }
    }

    // MARK: - Cached Media & Source App Icons

    func thumbnailImage(for record: ClipboardRecord) -> NSImage? {
        if let thumbPath = record.thumbRelativePath, let cached = thumbnailCache[thumbPath] {
            return cached
        }
        if let mediaPath = record.mediaRelativePath, let cached = thumbnailCache[mediaPath] {
            return cached
        }
        return nil
    }

    func sourceAppIcon(for record: ClipboardRecord) -> NSImage? {
        guard let bundleID = record.sourceAppBundleID, !bundleID.isEmpty else { return nil }
        if bundleID == AppConstants.bundleIdentifier {
            let iconTheme: AppTheme = settings.syncIconWithTheme ? settings.theme : .appleMonochrome
            return BrandIcons.appIconImage(for: iconTheme, style: settings.logoStyle, size: 32)
        }
        if let cached = appIconCache[bundleID] {
            return cached
        }
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let icon = NSWorkspace.shared.icon(forFile: appURL.path)
            icon.size = NSSize(width: 20, height: 20)
            appIconCache[bundleID] = icon
            return icon
        }
        return nil
    }

    func didSearchMatchOCR(for record: ClipboardRecord) -> Bool {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let ocr = record.ocrText, !ocr.isEmpty else { return false }
        return ocr.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private func preloadThumbnails(for records: [ClipboardRecord]) {
        let missingPaths: [String] = records.compactMap { rec in
            guard rec.isImageRecord else { return nil }
            let path = rec.thumbRelativePath ?? rec.mediaRelativePath
            guard let path, thumbnailCache[path] == nil else { return nil }
            return path
        }
        guard !missingPaths.isEmpty else { return }

        Task { [weak self] in
            guard let self else { return }
            var loaded: [String: NSImage] = [:]
            for path in missingPaths.prefix(40) {
                do {
                    let data = try await self.coordinator.clipboardService.loadMediaData(relativePath: path)
                    if let image = NSImage(data: data) {
                        loaded[path] = image
                    }
                } catch {
                    AppLogger.clipboard.debug("Thumbnail preload skipped for \(path, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
            guard !loaded.isEmpty else { return }
            for (k, v) in loaded {
                self.thumbnailCache[k] = v
            }
            if self.thumbnailCache.count > 120 {
                let keepKeys = Set(self.items.prefix(60).compactMap { $0.thumbRelativePath ?? $0.mediaRelativePath })
                self.thumbnailCache = self.thumbnailCache.filter { keepKeys.contains($0.key) }
            }
            self.objectWillChange.send()
        }
    }

    func applyEditedImage(_ asset: CapturedImageAsset, for record: ClipboardRecord) {
        guard let pngData = asset.pngData(), let image = NSImage(data: pngData) else { return }
        if self.selectedID == record.id {
            self.selectedFullImageData = pngData
            self.selectedFullImage = image
        }
        if let thumbPath = record.thumbRelativePath {
            thumbnailCache[thumbPath] = image
        }
        if let mediaPath = record.mediaRelativePath {
            thumbnailCache[mediaPath] = image
        }
    }

    func loadSelectedFullImageIfNeeded() {
        loadFullImageTask?.cancel()
        guard let record = selectedRecord,
              record.isImageRecord,
              let path = record.mediaRelativePath else {
            selectedFullImage = nil
            selectedFullImageData = nil
            return
        }

        let targetID = record.id
        loadFullImageTask = Task { [weak self] in
            guard let self else { return }
            do {
                let data = try await self.coordinator.clipboardService.loadMediaData(relativePath: path)
                guard !Task.isCancelled, self.selectedID == targetID else { return }
                self.selectedFullImageData = data
                self.selectedFullImage = NSImage(data: data)
            } catch {
                guard !Task.isCancelled, self.selectedID == targetID else { return }
                AppLogger.clipboard.error("Full image load failed for \(path, privacy: .public): \(error.localizedDescription, privacy: .public)")
                self.selectedFullImage = nil
                self.selectedFullImageData = nil
            }
        }
    }

    func exportRecord(
        _ record: ClipboardRecord,
        format: ClipboardExportFormat,
        overrideMode: ExportSaveMode
    ) {
        let settings = coordinator.settingsStore.settings
        let lang = settings.language
        let palette = settings.resolvedPalette
        let stamp = Self.exportFileStamp()

        switch format {
        case .imagePNG, .imageJPEG:
            guard let path = record.mediaRelativePath else {
                ToastHUD.shared.show(
                    L10n.text("当前记录没有可导出的图片", "No image available to export", language: lang),
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
                return
            }
            let cachedData = (selectedID == record.id) ? selectedFullImageData : nil
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    let pngData: Data
                    if let cachedData {
                        pngData = cachedData
                    } else {
                        pngData = try await self.coordinator.clipboardService.loadMediaData(relativePath: path)
                    }
                    let outputData: Data
                    let ext: String
                    let contentType: UTType
                    if format == .imageJPEG {
                        guard let rep = NSBitmapImageRep(data: pngData),
                              let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.90]) else {
                            ToastHUD.shared.show(
                                L10n.text("JPEG 编码失败", "Failed to encode JPEG", language: lang),
                                systemImage: "exclamationmark.triangle",
                                palette: palette
                            )
                            return
                        }
                        outputData = jpeg
                        ext = "jpg"
                        contentType = .jpeg
                    } else {
                        outputData = pngData
                        ext = "png"
                        contentType = .png
                    }
                    guard let targetURL = try self.coordinator.exportManager.resolveExportFileURL(
                        category: .screenshot,
                        suggestedFileName: "ScreenMind_Clip_\(stamp).\(ext)",
                        allowedContentTypes: [contentType],
                        settings: settings,
                        overrideMode: overrideMode
                    ) else {
                        return
                    }
                    try outputData.write(to: targetURL, options: .atomic)
                    ToastHUD.shared.show(
                        L10n.text("已保存 \(targetURL.lastPathComponent)", "Saved \(targetURL.lastPathComponent)", language: lang),
                        systemImage: "square.and.arrow.down",
                        palette: palette
                    )
                } catch {
                    ToastHUD.shared.show(
                        L10n.text("保存失败：\(error.localizedDescription)", "Save failed: \(error.localizedDescription)", language: lang),
                        systemImage: "exclamationmark.triangle",
                        palette: palette
                    )
                }
            }

        case .ocrMarkdown, .ocrPlainText, .textMarkdown, .textPlainText:
            let content: String
            switch format {
            case .ocrMarkdown, .ocrPlainText:
                content = record.ocrText ?? ""
            default:
                content = record.textContent ?? ""
            }
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                ToastHUD.shared.show(
                    L10n.text("当前记录没有可导出的文本", "No text available to export", language: lang),
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
                return
            }
            let isMarkdown = (format == .ocrMarkdown || format == .textMarkdown)
            let ext = isMarkdown ? "md" : "txt"
            let contentType: UTType = isMarkdown
                ? (UTType(filenameExtension: "md") ?? .plainText)
                : .plainText
            do {
                guard let targetURL = try coordinator.exportManager.resolveExportFileURL(
                    category: .ocrText,
                    suggestedFileName: "ScreenMind_Clip_\(stamp).\(ext)",
                    allowedContentTypes: [contentType],
                    settings: settings,
                    overrideMode: overrideMode
                ) else {
                    return
                }
                try Data(content.utf8).write(to: targetURL, options: .atomic)
                ToastHUD.shared.show(
                    L10n.text("已保存 \(targetURL.lastPathComponent)", "Saved \(targetURL.lastPathComponent)", language: lang),
                    systemImage: "square.and.arrow.down",
                    palette: palette
                )
            } catch {
                ToastHUD.shared.show(
                    L10n.text("保存失败：\(error.localizedDescription)", "Save failed: \(error.localizedDescription)", language: lang),
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
            }

        case .fileCopy:
            let firstPath = (record.textContent ?? "")
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            guard let firstPath, FileManager.default.fileExists(atPath: firstPath) else {
                exportRecord(record, format: .textPlainText, overrideMode: overrideMode)
                return
            }
            let sourceURL = URL(fileURLWithPath: firstPath)
            let ext = sourceURL.pathExtension
            let allowedTypes: [UTType] = ext.isEmpty ? [.data] : [UTType(filenameExtension: ext) ?? .data]
            do {
                guard let targetURL = try coordinator.exportManager.resolveExportFileURL(
                    category: .ocrText,
                    suggestedFileName: sourceURL.lastPathComponent,
                    allowedContentTypes: allowedTypes,
                    settings: settings,
                    overrideMode: overrideMode
                ) else {
                    return
                }
                if FileManager.default.fileExists(atPath: targetURL.path) {
                    try FileManager.default.removeItem(at: targetURL)
                }
                try FileManager.default.copyItem(at: sourceURL, to: targetURL)
                ToastHUD.shared.show(
                    L10n.text("已保存 \(targetURL.lastPathComponent)", "Saved \(targetURL.lastPathComponent)", language: lang),
                    systemImage: "square.and.arrow.down",
                    palette: palette
                )
            } catch {
                ToastHUD.shared.show(
                    L10n.text("保存失败：\(error.localizedDescription)", "Save failed: \(error.localizedDescription)", language: lang),
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
            }
        }
    }

    private static func exportFileStamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd_HHmmss"
        return f.string(from: Date())
    }

    private func replaceRecordInPlace(_ updated: ClipboardRecord) {
        if let idx = items.firstIndex(where: { $0.id == updated.id }) {
            items[idx] = updated
        }
    }

    private func flashCopiedFeedback(for id: UUID, pasted: Bool = false) {
        copiedFlashTask?.cancel()
        copiedFlashWasPasted = pasted
        copiedFlashItemID = id
        copiedFlashTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            if self?.copiedFlashItemID == id {
                self?.copiedFlashItemID = nil
                self?.copiedFlashWasPasted = false
            }
        }
    }

    // MARK: - Formatting Helpers

    private static let chineseDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年MM月dd日 HH:mm"
        return f
    }()

    private static let englishDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMM d, yyyy HH:mm"
        return f
    }()

    static func formatMaccyTimestamp(_ date: Date, language: AppLanguage = .zhHans) -> String {
        language == .en ? englishDateFormatter.string(from: date) : chineseDateFormatter.string(from: date)
    }

    static func formatRelativeTime(_ date: Date, language: AppLanguage = .zhHans) -> String {
        let delta = max(0, Int(Date().timeIntervalSince(date)))
        if delta < 60 { return L10n.text("刚刚", "Just now", language: language) }
        if delta < 3600 { return L10n.text("\(delta / 60) 分钟前", "\(delta / 60)m ago", language: language) }
        if delta < 86_400 { return L10n.text("\(delta / 3600) 小时前", "\(delta / 3600)h ago", language: language) }
        return L10n.text("\(delta / 86_400) 天前", "\(delta / 86_400)d ago", language: language)
    }

    static func highlightedAttributedString(
        _ text: String,
        query: String,
        palette: ThemePalette,
        useReadingSurfaceColors: Bool = false
    ) -> AttributedString {
        var attributed = AttributedString(text)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return attributed }

        let fgHex = useReadingSurfaceColors ? palette.readTextPrimaryHex : palette.textPrimaryHex
        var searchStart = text.startIndex
        while searchStart < text.endIndex,
              let range = text.range(
                  of: trimmed,
                  options: [.caseInsensitive, .diacriticInsensitive],
                  range: searchStart..<text.endIndex
              ) {
            if let attrRange = Range(range, in: attributed) {
                attributed[attrRange].backgroundColor = Color(hex: palette.highlightActiveMatchHex).opacity(0.45)
                attributed[attrRange].foregroundColor = Color(hex: fgHex)
            }
            searchStart = range.upperBound
        }
        return attributed
    }
}
