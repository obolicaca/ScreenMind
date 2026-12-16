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
}
