import Foundation
import ScreenMindCore
import ScreenMindStorage
import Testing

@Suite("ScreenMindStorage SQLite3 WAL v1")
struct ScreenMindStorageTests {
    private func makeTempStore() throws -> (SQLiteStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("screenmind-storage-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dbURL = dir.appendingPathComponent("screenmind.sqlite")
        return (SQLiteStore(databaseURL: dbURL), dir)
    }

    @Test("System SQLite version is available and database filename matches spec")
    func sqliteVersionIsAvailable() {
        #expect(!SQLiteStore.sqliteVersion.isEmpty)
        #expect(StoragePaths.databaseURL().lastPathComponent == "screenmind.sqlite")
    }

    @Test("Schema initialization enables WAL, sets user_version to 1, and seeds 4 built-in AI prompts")
    func schemaMigrationAndPromptSeeds() async throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        try await store.initializeSchema()
        let version = try await store.currentSchemaVersion()
        let mode = try await store.journalMode()
        let prompts = try await store.listPrompts()

        #expect(version == 1)
        #expect(mode.lowercased() == "wal")
        #expect(prompts.count == 4)
        #expect(prompts.map(\.name) == ["总结要点", "解释代码", "诊断报错", "提取表格"])

        // Idempotent re-initialization must not duplicate seed prompts
        try await store.initializeSchema()
        let promptsAgain = try await store.listPrompts()
        #expect(promptsAgain.count == 4)
    }

    @Test("AI conversation and message CRUD persists citations/reasoning and cascades delete + cleans media")
    func aiConversationCrudAndCascade() async throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await store.initializeSchema()

        let fakePNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let relPath = try await store.saveAIMediaImage(pngData: fakePNG)
        let loaded = try await store.loadMediaData(relativePath: relPath)
        #expect(loaded == fakePNG)

        let conversation = AIConversationRecord(
            title: "ScreenCaptureKit 音频排查",
            providerID: "openAICompatible",
            modelName: "openai/gpt-4o"
        )
        try await store.createConversation(conversation)

        let userMsg = AIMessageRecord(
            conversationID: conversation.id,
            role: "user",
            content: "如何同时采集系统音频？",
            attachments: [AIMessageAttachmentMetadata(kind: "image", mediaRelativePath: relPath, label: "窗口截图")]
        )
        let assistantMsg = AIMessageRecord(
            conversationID: conversation.id,
            role: "assistant",
            content: "在 SCStreamConfiguration 设置 capturesAudio = true。",
            reasoningContent: "先核对 macOS 13+ ScreenCaptureKit API...",
            citations: [AICitationRecord(index: 1, title: "Apple Docs", url: "https://developer.apple.com", snippet: "capturesAudio")]
        )
        try await store.appendMessage(userMsg)
        try await store.appendMessage(assistantMsg)

        let conversations = try await store.listConversations(limit: 10)
        #expect(conversations.count == 1)
        #expect(conversations.first?.title == "ScreenCaptureKit 音频排查")

        let fetched = try await store.fetchMessages(conversationID: conversation.id)
        #expect(fetched.count == 2)
        #expect(fetched[0].attachments.first?.mediaRelativePath == relPath)
        #expect(fetched[1].reasoningContent == "先核对 macOS 13+ ScreenCaptureKit API...")
        #expect(fetched[1].citations.first?.title == "Apple Docs")

        // Delete conversation must cascade messages and clean attached media file
        try await store.deleteConversation(id: conversation.id)
        let afterDelete = try await store.fetchMessages(conversationID: conversation.id)
        #expect(afterDelete.isEmpty)
        let loadedAfterDelete = try? await store.loadMediaData(relativePath: relPath)
        #expect(loadedAfterDelete == nil)
    }

    @Test("Built-in AI prompt templates localize cleanly in English while preserving user-edited & custom prompts")
    func builtinPromptLocalizationAndUserEditPreservation() async throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await store.initializeSchema()

        let seeded = try await store.listPrompts()
        #expect(seeded.count == 4)

        // Chinese mode returns original seeded names & bodies
        #expect(seeded.map { $0.localizedDisplayName(for: .zhHans) } == ["总结要点", "解释代码", "诊断报错", "提取表格"])

        // English mode returns crisp ASCII names & English prompt instructions (zero CJK leakage)
        let enNames = seeded.map { $0.localizedDisplayName(for: .en) }
        #expect(enNames == ["Summarize", "Explain Code", "Diagnose Error", "Extract Table"])
        for prompt in seeded {
            let enBody = prompt.localizedPromptBody(for: .en)
            #expect(enBody != prompt.promptBody)
            #expect(enBody.allSatisfy { $0.isASCII })
        }

        // User-customized built-in prompt (renamed or edited body) is preserved untouched
        var editedBuiltin = seeded[0]
        editedBuiltin.name = "我的自定义总结"
        editedBuiltin.promptBody = "Custom user body"
        #expect(editedBuiltin.localizedDisplayName(for: .en) == "我的自定义总结")
        #expect(editedBuiltin.localizedPromptBody(for: .en) == "Custom user body")

        // Non-builtin custom prompt is never altered
        let custom = AIPromptTemplate(
            name: "总结要点",
            icon: "sparkles",
            promptBody: "用户自建同名模板",
            sortOrder: 99,
            isBuiltin: false
        )
        #expect(custom.localizedDisplayName(for: .en) == "总结要点")
        #expect(custom.localizedPromptBody(for: .en) == "用户自建同名模板")
    }

    @Test("Custom AI prompts support upsert and deletion")
    func customPromptCrud() async throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await store.initializeSchema()

        let custom = AIPromptTemplate(
            name: "提炼架构图",
            icon: "square.stack.3d.up",
            promptBody: "请将以下内容提炼为 Mermaid 架构图。",
            sortOrder: 99,
            isBuiltin: false
        )
        try await store.upsertPrompt(custom)
        var all = try await store.listPrompts()
        #expect(all.contains(where: { $0.id == custom.id && $0.name == "提炼架构图" }))

        try await store.deletePrompt(id: custom.id)
        all = try await store.listPrompts()
        #expect(!all.contains(where: { $0.id == custom.id }))
    }

    @Test("Clipboard upsert deduplicates by hash and supports FTS5 trigram + short-query fallback search")
    func clipboardUpsertAndFtsSearch() async throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await store.initializeSchema()

        let rec1 = ClipboardRecord(
            contentType: "text",
            contentHash: "hash-swift-1",
            textContent: "ScreenCaptureKit 原生硬件编码录屏",
            sourceAppBundleID: "com.apple.dt.Xcode",
            sourceAppName: "Xcode",
            metaSummary: "18 字符"
        )
        try await store.upsertClipboard(rec1)
        // Re-upserting same content_hash must increment copy_count instead of duplicating
        try await store.upsertClipboard(rec1)

        let rec2 = ClipboardRecord(
            contentType: "image",
            contentHash: "hash-img-2",
            textContent: nil,
            ocrText: "AI 问答工作台与折角贴图",
            sourceAppBundleID: "com.screenmind.app",
            sourceAppName: "ScreenMind",
            metaSummary: "PNG 800×600"
        )
        try await store.upsertClipboard(rec2)

        let recent = try await store.recentClipboard(limit: 5)
        #expect(recent.count == 2)
        let firstRec = recent.first(where: { $0.contentHash == "hash-swift-1" })
        #expect(firstRec?.copyCount == 2)

        // >= 3 chars hits FTS5 trigram on both text_content and ocr_text
        let ftsHits = try await store.searchClipboard(query: "折角贴图", limit: 10)
        #expect(ftsHits.count == 1)
        #expect(ftsHits.first?.contentHash == "hash-img-2")

        // 1-2 chars falls back cleanly to LIKE without FTS5 empty-trigram miss
        let shortHits = try await store.searchClipboard(query: "AI", limit: 10)
        #expect(shortHits.count == 1)
        #expect(shortHits.first?.contentHash == "hash-img-2")

        // Deleting a clipboard record removes its associated media file on disk
        let imgRel = try await store.saveClipboardMediaImage(pngData: Data([0x89, 0x50, 0x4E, 0x47]))
        let mediaRec = ClipboardRecord(
            contentType: "image",
            contentHash: "hash-media-cleanup",
            mediaRelativePath: imgRel,
            sourceAppName: "ScreenMind"
        )
        try await store.upsertClipboard(mediaRec)
        let loadedBefore = try await store.loadMediaData(relativePath: imgRel)
        #expect(loadedBefore.count == 4)
        try await store.deleteClipboard(ids: [mediaRec.id])
        let loadedAfter = try? await store.loadMediaData(relativePath: imgRel)
        #expect(loadedAfter == nil)
    }

    @Test("updateClipboardOCRText refreshes FTS5 index so image clips are immediately searchable")
    func updateClipboardOCRTextRefreshesFTS() async throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await store.initializeSchema()

        let imageRecord = ClipboardRecord(
            contentType: "image",
            contentHash: "hash-bg-ocr-1",
            textContent: nil,
            ocrText: nil,
            sourceAppBundleID: "com.apple.Safari",
            sourceAppName: "Safari",
            metaSummary: "PNG 1200×800"
        )
        try await store.upsertClipboard(imageRecord)

        let before = try await store.searchClipboard(query: "数据库索引", filter: .image, limit: 20)
        #expect(before.isEmpty)

        try await store.updateClipboardOCRText(id: imageRecord.id, ocrText: "SQLite FTS5 数据库索引优化实践")

        let fetched = try await store.fetchClipboardItem(id: imageRecord.id)
        #expect(fetched?.ocrText == "SQLite FTS5 数据库索引优化实践")

        let chineseHits = try await store.searchClipboard(query: "数据库索引", filter: .image, limit: 20)
        #expect(chineseHits.count == 1)
        #expect(chineseHits.first?.id == imageRecord.id)

        let englishHits = try await store.searchClipboard(query: "FTS5", filter: .all, limit: 20)
        #expect(englishHits.count == 1)
        #expect(englishHits.first?.id == imageRecord.id)

        let shortHits = try await store.searchClipboard(query: "索引", filter: .image, limit: 20)
        #expect(shortHits.count == 1)
    }

    @Test("Filtered search, pin toggling, copy usage tracking, and hash lookup behave per Sub-PRD 04")
    func filteredSearchPinAndCopyUsage() async throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await store.initializeSchema()

        let now = Date()
        let imgRec = ClipboardRecord(
            contentType: "image",
            contentHash: "h-img",
            ocrText: "错误截图",
            sourceAppName: "ScreenMind",
            firstCopiedAt: now.addingTimeInterval(-300),
            lastCopiedAt: now.addingTimeInterval(-300)
        )
        let textRec = ClipboardRecord(
            contentType: "text",
            contentHash: "h-txt",
            textContent: "今天上午会议纪要",
            sourceAppName: "Notes",
            firstCopiedAt: now.addingTimeInterval(-200),
            lastCopiedAt: now.addingTimeInterval(-200)
        )
        let codeRec = ClipboardRecord(
            contentType: "code",
            contentHash: "h-code",
            textContent: "func greet() { print(\"hello\") }",
            sourceAppName: "Cursor",
            firstCopiedAt: now.addingTimeInterval(-100),
            lastCopiedAt: now.addingTimeInterval(-100)
        )
        let linkRec = ClipboardRecord(
            contentType: "link",
            contentHash: "h-link",
            textContent: "https://developer.apple.com/documentation",
            sourceAppName: "Safari",
            firstCopiedAt: now.addingTimeInterval(-50),
            lastCopiedAt: now.addingTimeInterval(-50)
        )

        for rec in [imgRec, textRec, codeRec, linkRec] {
            try await store.upsertClipboard(rec)
        }

        // Hash lookup returns canonical record
        let byHash = try await store.fetchClipboardItem(byContentHash: "h-code")
        #expect(byHash?.id == codeRec.id)

        // Pin oldest image item -> must float to very top regardless of timestamp
        try await store.setClipboardPinned(id: imgRec.id, isPinned: true)
        let allItems = try await store.searchClipboard(query: "", filter: .all, limit: 20)
        #expect(allItems.first?.id == imgRec.id)
        #expect(allItems.first?.isPinned == true)

        let pinnedOnly = try await store.searchClipboard(query: "", filter: .pinned, limit: 20)
        #expect(pinnedOnly.map(\.id) == [imgRec.id])

        let codeAndLink = try await store.searchClipboard(query: "", filter: .codeAndLink, limit: 20)
        #expect(Set(codeAndLink.map(\.id)) == Set([codeRec.id, linkRec.id]))

        let textOnly = try await store.searchClipboard(query: "", filter: .text, limit: 20)
        #expect(textOnly.map(\.id) == [textRec.id])

        // recordClipboardCopyUsage atomically increments copyCount & updates lastCopiedAt
        let usedAt = now.addingTimeInterval(60)
        let refreshed = try await store.recordClipboardCopyUsage(id: textRec.id, at: usedAt)
        #expect(refreshed?.copyCount == 2)
        #expect(abs((refreshed?.lastCopiedAt.timeIntervalSince1970 ?? 0) - usedAt.timeIntervalSince1970) < 0.01)
    }

    @Test("saveClipboardMedia persists original + thumb, prune preserves pinned, and orphan sweeper cleans stray files")
    func mediaSavePruneAndOrphanSweep() async throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await store.initializeSchema()

        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x01, 0x02])
        let thumb = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x03, 0x04])
        let savedPinned = try await store.saveClipboardMedia(pngData: png, thumbJPEGData: thumb)
        let savedExpired = try await store.saveClipboardMedia(pngData: png, thumbJPEGData: thumb)
        let orphanMedia = try await store.saveClipboardMedia(pngData: png, thumbJPEGData: thumb)

        let oldDate = Date().addingTimeInterval(-45 * 86_400)
        let pinnedRec = ClipboardRecord(
            contentType: "image",
            contentHash: "h-pinned-old",
            mediaRelativePath: savedPinned.mediaRelativePath,
            thumbRelativePath: savedPinned.thumbRelativePath,
            sourceAppName: "ScreenMind",
            isPinned: true,
            firstCopiedAt: oldDate,
            lastCopiedAt: oldDate
        )
        let expiredRec = ClipboardRecord(
            contentType: "image",
            contentHash: "h-unpinned-old",
            mediaRelativePath: savedExpired.mediaRelativePath,
            thumbRelativePath: savedExpired.thumbRelativePath,
            sourceAppName: "ScreenMind",
            isPinned: false,
            firstCopiedAt: oldDate,
            lastCopiedAt: oldDate
        )
        try await store.upsertClipboard(pinnedRec)
        try await store.upsertClipboard(expiredRec)

        let pruned = try await store.pruneExpiredClipboard(retentionDays: 30, maxItems: 100)
        #expect(pruned == 1)

        // Pinned record and its media survive; expired record and its media are removed
        #expect(try await store.fetchClipboardItem(id: pinnedRec.id) != nil)
        #expect(try await store.fetchClipboardItem(id: expiredRec.id) == nil)
        #expect(try await store.loadMediaData(relativePath: savedPinned.mediaRelativePath) == png)
        #expect(try await store.loadMediaData(relativePath: savedPinned.thumbRelativePath!) == thumb)
        #expect((try? await store.loadMediaData(relativePath: savedExpired.mediaRelativePath)) == nil)

        // Fresh orphan files are spared by the 30s TOCTOU grace window, while 0s sweep cleans them immediately
        let skippedFresh = try await store.sweepOrphanedClipboardMedia(minimumAgeSeconds: 30)
        #expect(skippedFresh == 0)
        #expect(try await store.loadMediaData(relativePath: orphanMedia.mediaRelativePath) == png)

        let sweptCount = try await store.sweepOrphanedClipboardMedia(minimumAgeSeconds: 0)
        #expect(sweptCount == 2)
        #expect((try? await store.loadMediaData(relativePath: orphanMedia.mediaRelativePath)) == nil)
        #expect((try? await store.loadMediaData(relativePath: orphanMedia.thumbRelativePath!)) == nil)
        #expect(try await store.loadMediaData(relativePath: savedPinned.mediaRelativePath) == png)
    }

    @Test("deleteClipboard(ids:) chunks >1,000 IDs cleanly inside a transaction without hitting SQLite bind limits")
    func bulkDeleteClipboardExceedingSQLiteBindLimit() async throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await store.initializeSchema()

        var idsToDelete: [UUID] = []
        idsToDelete.reserveCapacity(1150)
        for index in 0 ..< 1150 {
            let rec = ClipboardRecord(
                contentType: "text",
                contentHash: "bulk-del-\(index)",
                textContent: "Bulk delete record #\(index)",
                sourceAppName: "BatchTest"
            )
            idsToDelete.append(rec.id)
            try await store.upsertClipboard(rec)
        }

        var keptIDs: Set<UUID> = []
        for index in 0 ..< 5 {
            let rec = ClipboardRecord(
                contentType: "text",
                contentHash: "bulk-keep-\(index)",
                textContent: "Survivor record #\(index)",
                sourceAppName: "BatchTest"
            )
            keptIDs.insert(rec.id)
            try await store.upsertClipboard(rec)
        }

        try await store.deleteClipboard(ids: idsToDelete)

        let remaining = try await store.recentClipboard(limit: 50)
        #expect(remaining.count == 5)
        #expect(Set(remaining.map(\.id)) == keptIDs)
        let deletedLookup = try await store.fetchClipboardItem(id: idsToDelete[1000])
        #expect(deletedLookup == nil)
    }
}
