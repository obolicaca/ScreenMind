import Foundation
import ScreenMindCore
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private struct StoredAttachmentsEnvelope: Codable {
    var attachments: [AIMessageAttachmentMetadata]
    var reasoningContent: String?
}

private final class SQLiteConnectionHandle: @unchecked Sendable {
    let pointer: OpaquePointer

    init(_ pointer: OpaquePointer) {
        self.pointer = pointer
    }

    deinit {
        sqlite3_close_v2(pointer)
    }
}

/// Thread-safe SQLite3 WAL + FTS5 storage engine per ADR-0002.
/// All queries use parameterized statements and run inside actor isolation.
public actor SQLiteStore: StorageManaging {
    public let databaseURL: URL
    private let baseDirectoryURL: URL
    private var connection: SQLiteConnectionHandle?
    private var isInitialized = false

    public init(databaseURL: URL = StoragePaths.databaseURL()) {
        self.databaseURL = databaseURL
        self.baseDirectoryURL = databaseURL.deletingLastPathComponent()
    }

    public static var sqliteVersion: String {
        String(cString: sqlite3_libversion())
    }

    // MARK: - Lifecycle & Migrations

    public func initializeSchema() async throws {
        _ = try ensureReady()
    }

    public func currentSchemaVersion() async throws -> Int {
        let handle = try ensureReady()
        return try readUserVersion(on: handle)
    }

    public func journalMode() async throws -> String {
        let handle = try ensureReady()
        var stmt: OpaquePointer?
        try prepare("PRAGMA journal_mode;", on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else {
            return ""
        }
        return columnString(stmt, index: 0) ?? ""
    }

    // MARK: - Clipboard CRUD & FTS5 Search

    public func recentClipboard(limit: Int = 50) async throws -> [ClipboardRecord] {
        let handle = try ensureReady()
        let sql = """
        SELECT id, content_type, content_hash, text_content, ocr_text, media_path, thumb_path,
               source_app_id, source_app_name, meta_summary, is_pinned, copy_count, created_at, last_used_at
        FROM clipboard_items
        ORDER BY is_pinned DESC, last_used_at DESC
        LIMIT ?;
        """
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(max(1, limit)))
        return collectClipboardRecords(from: stmt)
    }

    public func searchClipboard(query: String, limit: Int = 100) async throws -> [ClipboardRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return try await recentClipboard(limit: limit)
        }

        let handle = try ensureReady()
        let effectiveLimit = Int32(max(1, limit))

        // Trigram FTS5 requires >= 3 characters; short 1-2 char queries cleanly fall back to LIKE.
        if trimmed.count < 3 {
            let sql = """
            SELECT id, content_type, content_hash, text_content, ocr_text, media_path, thumb_path,
                   source_app_id, source_app_name, meta_summary, is_pinned, copy_count, created_at, last_used_at
            FROM clipboard_items
            WHERE text_content LIKE ? ESCAPE '\\'
               OR ocr_text LIKE ? ESCAPE '\\'
               OR source_app_name LIKE ? ESCAPE '\\'
            ORDER BY is_pinned DESC, last_used_at DESC
            LIMIT ?;
            """
            var stmt: OpaquePointer?
            try prepare(sql, on: handle, statement: &stmt)
            defer { sqlite3_finalize(stmt) }
            let escaped = escapeLikePattern(trimmed)
            let pattern = "%\(escaped)%"
            bindText(stmt, index: 1, value: pattern)
            bindText(stmt, index: 2, value: pattern)
            bindText(stmt, index: 3, value: pattern)
            sqlite3_bind_int(stmt, 4, effectiveLimit)
            return collectClipboardRecords(from: stmt)
        }

        let sql = """
        SELECT c.id, c.content_type, c.content_hash, c.text_content, c.ocr_text, c.media_path, c.thumb_path,
               c.source_app_id, c.source_app_name, c.meta_summary, c.is_pinned, c.copy_count, c.created_at, c.last_used_at
        FROM clipboard_items c
        INNER JOIN clipboard_fts f ON f.rowid = c.rowid
        WHERE clipboard_fts MATCH ?
        ORDER BY c.is_pinned DESC, c.last_used_at DESC
        LIMIT ?;
        """
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        let ftsQuery = "\"\(trimmed.replacingOccurrences(of: "\"", with: "\"\""))\""
        bindText(stmt, index: 1, value: ftsQuery)
        sqlite3_bind_int(stmt, 2, effectiveLimit)
        return collectClipboardRecords(from: stmt)
    }

    public func upsertClipboard(_ record: ClipboardRecord) async throws {
        let handle = try ensureReady()
        let sql = """
        INSERT INTO clipboard_items (
            id, content_type, content_hash, text_content, ocr_text, media_path, thumb_path,
            source_app_id, source_app_name, meta_summary, is_pinned, copy_count, created_at, last_used_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(content_hash) DO UPDATE SET
            copy_count = clipboard_items.copy_count + 1,
            last_used_at = excluded.last_used_at,
            text_content = COALESCE(excluded.text_content, clipboard_items.text_content),
            ocr_text = COALESCE(excluded.ocr_text, clipboard_items.ocr_text),
            media_path = COALESCE(excluded.media_path, clipboard_items.media_path),
            thumb_path = COALESCE(excluded.thumb_path, clipboard_items.thumb_path),
            meta_summary = CASE WHEN excluded.meta_summary != '' THEN excluded.meta_summary ELSE clipboard_items.meta_summary END;
        """
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }

        bindText(stmt, index: 1, value: record.id.uuidString)
        bindText(stmt, index: 2, value: record.contentType)
        bindText(stmt, index: 3, value: record.contentHash)
        bindOptionalText(stmt, index: 4, value: record.textContent)
        bindOptionalText(stmt, index: 5, value: record.ocrText)
        bindOptionalText(stmt, index: 6, value: record.mediaRelativePath)
        bindOptionalText(stmt, index: 7, value: record.thumbRelativePath)
        bindOptionalText(stmt, index: 8, value: record.sourceAppBundleID)
        bindText(stmt, index: 9, value: record.sourceAppName)
        bindText(stmt, index: 10, value: record.metaSummary)
        sqlite3_bind_int(stmt, 11, record.isPinned ? 1 : 0)
        sqlite3_bind_int(stmt, 12, Int32(max(1, record.copyCount)))
        sqlite3_bind_int64(stmt, 13, Self.unixMillis(record.firstCopiedAt))
        sqlite3_bind_int64(stmt, 14, Self.unixMillis(record.lastCopiedAt))

        try stepDone(stmt, on: handle)
    }

    public func deleteClipboard(ids: [UUID]) async throws {
        guard !ids.isEmpty else { return }
        let handle = try ensureReady()
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")

        let mediaPaths = queryClipboardMediaPaths(
            sql: "SELECT media_path, thumb_path FROM clipboard_items WHERE id IN (\(placeholders));",
            bind: { stmt in
                for (idx, id) in ids.enumerated() {
                    bindText(stmt, index: Int32(idx + 1), value: id.uuidString)
                }
            },
            on: handle
        )

        let sql = "DELETE FROM clipboard_items WHERE id IN (\(placeholders));"
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        for (idx, id) in ids.enumerated() {
            bindText(stmt, index: Int32(idx + 1), value: id.uuidString)
        }
        try stepDone(stmt, on: handle)
        removeMediaFiles(relativePaths: mediaPaths)
    }

    public func clearClipboard(includePinned: Bool) async throws {
        let handle = try ensureReady()
        let selectSQL = includePinned
            ? "SELECT media_path, thumb_path FROM clipboard_items;"
            : "SELECT media_path, thumb_path FROM clipboard_items WHERE is_pinned = 0;"
        let mediaPaths = queryClipboardMediaPaths(sql: selectSQL, bind: { _ in }, on: handle)

        let sql = includePinned
            ? "DELETE FROM clipboard_items;"
            : "DELETE FROM clipboard_items WHERE is_pinned = 0;"
        try execute(sql, on: handle)
        removeMediaFiles(relativePaths: mediaPaths)
    }

    public func pruneExpiredClipboard(retentionDays: Int, maxItems: Int) async throws -> Int {
        let handle = try ensureReady()
        let cutoffDate = Date().addingTimeInterval(-TimeInterval(max(1, retentionDays)) * 86_400)
        let cutoffMs = Self.unixMillis(cutoffDate)

        var deleted = 0
        do {
            let expiredMedia = queryClipboardMediaPaths(
                sql: "SELECT media_path, thumb_path FROM clipboard_items WHERE is_pinned = 0 AND last_used_at < ?;",
                bind: { sqlite3_bind_int64($0, 1, cutoffMs) },
                on: handle
            )
            var stmt: OpaquePointer?
            try prepare("DELETE FROM clipboard_items WHERE is_pinned = 0 AND last_used_at < ?;", on: handle, statement: &stmt)
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int64(stmt, 1, cutoffMs)
            try stepDone(stmt, on: handle)
            deleted += Int(sqlite3_changes(handle))
            removeMediaFiles(relativePaths: expiredMedia)
        }

        if maxItems > 0 {
            let overflowMedia = queryClipboardMediaPaths(
                sql: """
                SELECT media_path, thumb_path FROM clipboard_items
                WHERE id IN (
                    SELECT id FROM clipboard_items
                    WHERE is_pinned = 0
                    ORDER BY last_used_at DESC
                    LIMIT -1 OFFSET ?
                );
                """,
                bind: { sqlite3_bind_int($0, 1, Int32(maxItems)) },
                on: handle
            )
            let overflowSQL = """
            DELETE FROM clipboard_items
            WHERE id IN (
                SELECT id FROM clipboard_items
                WHERE is_pinned = 0
                ORDER BY last_used_at DESC
                LIMIT -1 OFFSET ?
            );
            """
            var stmt: OpaquePointer?
            try prepare(overflowSQL, on: handle, statement: &stmt)
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, Int32(maxItems))
            try stepDone(stmt, on: handle)
            deleted += Int(sqlite3_changes(handle))
            removeMediaFiles(relativePaths: overflowMedia)
        }
        return deleted
    }

    // MARK: - AI Conversations & Messages

    public func createConversation(_ conversation: AIConversationRecord) async throws {
        let handle = try ensureReady()
        let sql = """
        INSERT INTO ai_conversations (id, title, provider_id, model_name, is_pinned, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }

        bindText(stmt, index: 1, value: conversation.id.uuidString)
        bindText(stmt, index: 2, value: conversation.title)
        bindText(stmt, index: 3, value: conversation.providerID)
        bindText(stmt, index: 4, value: conversation.modelName)
        sqlite3_bind_int(stmt, 5, conversation.isPinned ? 1 : 0)
        sqlite3_bind_int64(stmt, 6, Self.unixMillis(conversation.createdAt))
        sqlite3_bind_int64(stmt, 7, Self.unixMillis(conversation.updatedAt))
        try stepDone(stmt, on: handle)
    }

    public func updateConversation(_ conversation: AIConversationRecord) async throws {
        let handle = try ensureReady()
        let sql = """
        UPDATE ai_conversations
        SET title = ?, provider_id = ?, model_name = ?, is_pinned = ?, updated_at = ?
        WHERE id = ?;
        """
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }

        bindText(stmt, index: 1, value: conversation.title)
        bindText(stmt, index: 2, value: conversation.providerID)
        bindText(stmt, index: 3, value: conversation.modelName)
        sqlite3_bind_int(stmt, 4, conversation.isPinned ? 1 : 0)
        sqlite3_bind_int64(stmt, 5, Self.unixMillis(conversation.updatedAt))
        bindText(stmt, index: 6, value: conversation.id.uuidString)
        try stepDone(stmt, on: handle)
    }

    public func listConversations(limit: Int = 50) async throws -> [AIConversationRecord] {
        let handle = try ensureReady()
        let sql = """
        SELECT id, title, provider_id, model_name, is_pinned, created_at, updated_at
        FROM ai_conversations
        ORDER BY is_pinned DESC, updated_at DESC
        LIMIT ?;
        """
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(max(1, limit)))

        var results: [AIConversationRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idStr = columnString(stmt, index: 0), let id = UUID(uuidString: idStr) else { continue }
            results.append(
                AIConversationRecord(
                    id: id,
                    title: columnString(stmt, index: 1) ?? "",
                    providerID: columnString(stmt, index: 2) ?? "",
                    modelName: columnString(stmt, index: 3) ?? "",
                    isPinned: sqlite3_column_int(stmt, 4) != 0,
                    createdAt: Self.date(fromUnixMillis: sqlite3_column_int64(stmt, 5)),
                    updatedAt: Self.date(fromUnixMillis: sqlite3_column_int64(stmt, 6))
                )
            )
        }
        return results
    }

    public func deleteConversation(id: UUID) async throws {
        let handle = try ensureReady()
        let existingMessages = try await fetchMessages(conversationID: id)
        let mediaPaths = existingMessages.flatMap { $0.attachments.compactMap(\.mediaRelativePath) }

        var stmt: OpaquePointer?
        try prepare("DELETE FROM ai_conversations WHERE id = ?;", on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: id.uuidString)
        try stepDone(stmt, on: handle)

        // Clean associated media files under media/ai/ after cascade deletion
        let fm = FileManager.default
        for rel in mediaPaths {
            let fileURL = baseDirectoryURL.appendingPathComponent(rel)
            if fm.fileExists(atPath: fileURL.path) {
                try? fm.removeItem(at: fileURL)
            }
        }
    }

    public func appendMessage(_ message: AIMessageRecord) async throws {
        let handle = try ensureReady()
        let sql = """
        INSERT INTO ai_messages (id, conversation_id, role, content, attachments_json, citations_json, created_at)
        VALUES (?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }

        let attachmentsJSON = encodeAttachmentsEnvelope(
            attachments: message.attachments,
            reasoningContent: message.reasoningContent
        )
        let citationsJSON = encodeCitations(message.citations)

        bindText(stmt, index: 1, value: message.id.uuidString)
        bindText(stmt, index: 2, value: message.conversationID.uuidString)
        bindText(stmt, index: 3, value: message.role)
        bindText(stmt, index: 4, value: message.content)
        bindOptionalText(stmt, index: 5, value: attachmentsJSON)
        bindOptionalText(stmt, index: 6, value: citationsJSON)
        sqlite3_bind_int64(stmt, 7, Self.unixMillis(message.createdAt))
        try stepDone(stmt, on: handle)

        // Bump parent conversation updated_at
        var touchStmt: OpaquePointer?
        try prepare("UPDATE ai_conversations SET updated_at = ? WHERE id = ?;", on: handle, statement: &touchStmt)
        defer { sqlite3_finalize(touchStmt) }
        sqlite3_bind_int64(touchStmt, 1, Self.unixMillis(message.createdAt))
        bindText(touchStmt, index: 2, value: message.conversationID.uuidString)
        try stepDone(touchStmt, on: handle)
    }

    public func fetchMessages(conversationID: UUID) async throws -> [AIMessageRecord] {
        let handle = try ensureReady()
        let sql = """
        SELECT id, conversation_id, role, content, attachments_json, citations_json, created_at
        FROM ai_messages
        WHERE conversation_id = ?
        ORDER BY created_at ASC;
        """
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: conversationID.uuidString)

        var results: [AIMessageRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idStr = columnString(stmt, index: 0), let id = UUID(uuidString: idStr),
                  let convStr = columnString(stmt, index: 1), let convID = UUID(uuidString: convStr) else { continue }
            let role = columnString(stmt, index: 2) ?? "user"
            let content = columnString(stmt, index: 3) ?? ""
            let (attachments, reasoning) = decodeAttachmentsEnvelope(columnString(stmt, index: 4))
            let citations = decodeCitations(columnString(stmt, index: 5))
            let createdAt = Self.date(fromUnixMillis: sqlite3_column_int64(stmt, 6))
            results.append(
                AIMessageRecord(
                    id: id,
                    conversationID: convID,
                    role: role,
                    content: content,
                    reasoningContent: reasoning,
                    attachments: attachments,
                    citations: citations,
                    createdAt: createdAt
                )
            )
        }
        return results
    }

    // MARK: - AI Quick Prompts

    public func listPrompts() async throws -> [AIPromptTemplate] {
        let handle = try ensureReady()
        let sql = """
        SELECT id, name, icon, prompt_body, sort_order, is_builtin
        FROM ai_prompts
        ORDER BY sort_order ASC, name ASC;
        """
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }

        var results: [AIPromptTemplate] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idStr = columnString(stmt, index: 0), let id = UUID(uuidString: idStr) else { continue }
            results.append(
                AIPromptTemplate(
                    id: id,
                    name: columnString(stmt, index: 1) ?? "",
                    icon: columnString(stmt, index: 2) ?? "sparkles",
                    promptBody: columnString(stmt, index: 3) ?? "",
                    sortOrder: Int(sqlite3_column_int(stmt, 4)),
                    isBuiltin: sqlite3_column_int(stmt, 5) != 0
                )
            )
        }
        return results
    }

    public func upsertPrompt(_ prompt: AIPromptTemplate) async throws {
        let handle = try ensureReady()
        let sql = """
        INSERT INTO ai_prompts (id, name, icon, prompt_body, sort_order, is_builtin)
        VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            name = excluded.name,
            icon = excluded.icon,
            prompt_body = excluded.prompt_body,
            sort_order = excluded.sort_order,
            is_builtin = excluded.is_builtin;
        """
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }

        bindText(stmt, index: 1, value: prompt.id.uuidString)
        bindText(stmt, index: 2, value: prompt.name)
        bindText(stmt, index: 3, value: prompt.icon)
        bindText(stmt, index: 4, value: prompt.promptBody)
        sqlite3_bind_int(stmt, 5, Int32(prompt.sortOrder))
        sqlite3_bind_int(stmt, 6, prompt.isBuiltin ? 1 : 0)
        try stepDone(stmt, on: handle)
    }

    public func deletePrompt(id: UUID) async throws {
        let handle = try ensureReady()
        var stmt: OpaquePointer?
        try prepare("DELETE FROM ai_prompts WHERE id = ?;", on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: id.uuidString)
        try stepDone(stmt, on: handle)
    }

    // MARK: - Media File Persistence

    public func saveAIMediaImage(pngData: Data) async throws -> String {
        try saveMedia(data: pngData, subdirectory: "media/ai", fileExtension: "png")
    }

    public func saveClipboardMediaImage(pngData: Data) async throws -> String {
        try saveMedia(data: pngData, subdirectory: "media/clipboard", fileExtension: "png")
    }

    public func loadMediaData(relativePath: String) async throws -> Data {
        let url = baseDirectoryURL.appendingPathComponent(relativePath)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ScreenMindError.storageError("媒体文件不存在：\(relativePath)")
        }
        return try Data(contentsOf: url)
    }

    private func saveMedia(data: Data, subdirectory: String, fileExtension: String) throws -> String {
        let dirURL = baseDirectoryURL.appendingPathComponent(subdirectory, isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let fileName = "\(UUID().uuidString).\(fileExtension)"
        let fileURL = dirURL.appendingPathComponent(fileName)
        try data.write(to: fileURL, options: .atomic)
        return "\(subdirectory)/\(fileName)"
    }

    // MARK: - Low-Level SQLite Helpers

    private func ensureReady() throws -> OpaquePointer {
        if let connection, isInitialized {
            return connection.pointer
        }
        let handle = try openDatabaseIfNeeded()
        if !isInitialized {
            try execute("PRAGMA journal_mode = WAL;", on: handle)
            try execute("PRAGMA foreign_keys = ON;", on: handle)
            try execute("PRAGMA synchronous = NORMAL;", on: handle)
            try execute("PRAGMA busy_timeout = 5000;", on: handle)
            let version = try readUserVersion(on: handle)
            if version < SchemaMigration.latestVersion {
                try execute("BEGIN IMMEDIATE TRANSACTION;", on: handle)
                do {
                    if version < 1 {
                        for sql in SchemaMigration.v1Statements {
                            try execute(sql, on: handle)
                        }
                        try seedBuiltinPrompts(on: handle)
                        try execute("PRAGMA user_version = 1;", on: handle)
                    }
                    try execute("COMMIT TRANSACTION;", on: handle)
                } catch {
                    try? execute("ROLLBACK TRANSACTION;", on: handle)
                    createBackupIfPossible()
                    throw error
                }
            }
            isInitialized = true
        }
        return handle
    }

    private func queryClipboardMediaPaths(
        sql: String,
        bind: (OpaquePointer?) -> Void,
        on handle: OpaquePointer
    ) -> [String] {
        var stmt: OpaquePointer?
        guard (try? prepare(sql, on: handle, statement: &stmt)) != nil else { return [] }
        defer { sqlite3_finalize(stmt) }
        bind(stmt)
        var paths: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let media = columnString(stmt, index: 0), !media.isEmpty { paths.append(media) }
            if let thumb = columnString(stmt, index: 1), !thumb.isEmpty { paths.append(thumb) }
        }
        return paths
    }

    private func removeMediaFiles(relativePaths: [String]) {
        let fm = FileManager.default
        for rel in relativePaths {
            let fileURL = baseDirectoryURL.appendingPathComponent(rel)
            if fm.fileExists(atPath: fileURL.path) {
                try? fm.removeItem(at: fileURL)
            }
        }
    }

    private func openDatabaseIfNeeded() throws -> OpaquePointer {
        if let connection { return connection.pointer }
        try FileManager.default.createDirectory(at: baseDirectoryURL, withIntermediateDirectories: true)
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let code = sqlite3_open_v2(databaseURL.path, &handle, flags, nil)
        guard code == SQLITE_OK, let opened = handle else {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "code=\(code)"
            if let handle { sqlite3_close_v2(handle) }
            throw ScreenMindError.storageError("无法打开数据库：\(msg)")
        }
        self.connection = SQLiteConnectionHandle(opened)
        return opened
    }

    private func seedBuiltinPrompts(on handle: OpaquePointer) throws {
        let sql = """
        INSERT OR IGNORE INTO ai_prompts (id, name, icon, prompt_body, sort_order, is_builtin)
        VALUES (?, ?, ?, ?, ?, ?);
        """
        for prompt in SchemaMigration.builtinPrompts {
            var stmt: OpaquePointer?
            try prepare(sql, on: handle, statement: &stmt)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: prompt.id.uuidString)
            bindText(stmt, index: 2, value: prompt.name)
            bindText(stmt, index: 3, value: prompt.icon)
            bindText(stmt, index: 4, value: prompt.promptBody)
            sqlite3_bind_int(stmt, 5, Int32(prompt.sortOrder))
            sqlite3_bind_int(stmt, 6, prompt.isBuiltin ? 1 : 0)
            try stepDone(stmt, on: handle)
        }
    }

    private func readUserVersion(on handle: OpaquePointer) throws -> Int {
        var stmt: OpaquePointer?
        try prepare("PRAGMA user_version;", on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int(stmt, 0))
    }

    private func execute(_ sql: String, on handle: OpaquePointer) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let code = sqlite3_exec(handle, sql, nil, nil, &errMsg)
        if code != SQLITE_OK {
            let message = errMsg.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(handle))
            sqlite3_free(errMsg)
            throw ScreenMindError.storageError("SQL 执行失败：\(message)")
        }
    }

    private func prepare(_ sql: String, on handle: OpaquePointer, statement: inout OpaquePointer?) throws {
        let code = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard code == SQLITE_OK else {
            let message = String(cString: sqlite3_errmsg(handle))
            throw ScreenMindError.storageError("SQL 预处理失败：\(message)")
        }
    }

    private func stepDone(_ stmt: OpaquePointer?, on handle: OpaquePointer) throws {
        let code = sqlite3_step(stmt)
        guard code == SQLITE_DONE || code == SQLITE_ROW else {
            let message = String(cString: sqlite3_errmsg(handle))
            throw ScreenMindError.storageError("SQL 写入失败：\(message)")
        }
    }

    private func bindText(_ stmt: OpaquePointer?, index: Int32, value: String) {
        sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
    }

    private func bindOptionalText(_ stmt: OpaquePointer?, index: Int32, value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func columnString(_ stmt: OpaquePointer?, index: Int32) -> String? {
        guard let cStr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cStr)
    }

    private func collectClipboardRecords(from stmt: OpaquePointer?) -> [ClipboardRecord] {
        var records: [ClipboardRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idStr = columnString(stmt, index: 0), let id = UUID(uuidString: idStr) else { continue }
            records.append(
                ClipboardRecord(
                    id: id,
                    contentType: columnString(stmt, index: 1) ?? "text",
                    contentHash: columnString(stmt, index: 2) ?? "",
                    textContent: columnString(stmt, index: 3),
                    ocrText: columnString(stmt, index: 4),
                    mediaRelativePath: columnString(stmt, index: 5),
                    thumbRelativePath: columnString(stmt, index: 6),
                    sourceAppBundleID: columnString(stmt, index: 7),
                    sourceAppName: columnString(stmt, index: 8) ?? "",
                    metaSummary: columnString(stmt, index: 9) ?? "",
                    isPinned: sqlite3_column_int(stmt, 10) != 0,
                    copyCount: Int(sqlite3_column_int(stmt, 11)),
                    firstCopiedAt: Self.date(fromUnixMillis: sqlite3_column_int64(stmt, 12)),
                    lastCopiedAt: Self.date(fromUnixMillis: sqlite3_column_int64(stmt, 13))
                )
            )
        }
        return records
    }

    private func encodeAttachmentsEnvelope(
        attachments: [AIMessageAttachmentMetadata],
        reasoningContent: String?
    ) -> String? {
        if attachments.isEmpty && (reasoningContent?.isEmpty ?? true) {
            return nil
        }
        let env = StoredAttachmentsEnvelope(attachments: attachments, reasoningContent: reasoningContent)
        guard let data = try? JSONEncoder().encode(env) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func decodeAttachmentsEnvelope(_ json: String?) -> ([AIMessageAttachmentMetadata], String?) {
        guard let json, let data = json.data(using: .utf8) else { return ([], nil) }
        if let env = try? JSONDecoder().decode(StoredAttachmentsEnvelope.self, from: data) {
            return (env.attachments, env.reasoningContent)
        }
        if let legacy = try? JSONDecoder().decode([AIMessageAttachmentMetadata].self, from: data) {
            return (legacy, nil)
        }
        return ([], nil)
    }

    private func encodeCitations(_ citations: [AICitationRecord]) -> String? {
        guard !citations.isEmpty, let data = try? JSONEncoder().encode(citations) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func decodeCitations(_ json: String?) -> [AICitationRecord] {
        guard let json, let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([AICitationRecord].self, from: data) else {
            return []
        }
        return decoded
    }

    private func escapeLikePattern(_ query: String) -> String {
        query
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    private func createBackupIfPossible() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: databaseURL.path) else { return }
        let stamp = Int(Date().timeIntervalSince1970)
        let backupURL = databaseURL.appendingPathExtension("bak.\(stamp)")
        try? fm.copyItem(at: databaseURL, to: backupURL)
    }

    private static func unixMillis(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000.0).rounded())
    }

    private static func date(fromUnixMillis ms: Int64) -> Date {
        Date(timeIntervalSince1970: TimeInterval(ms) / 1000.0)
    }
}
