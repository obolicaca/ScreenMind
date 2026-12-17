import Foundation
import ScreenMindCore
import SQLite3

/// Clipboard CRUD, filtered FTS5/LIKE search, OCR index refresh, copy-usage tracking,
/// retention pruning, and orphaned clipboard media sweeping for `SQLiteStore`.
extension SQLiteStore {
    public func recentClipboard(limit: Int = 50) async throws -> [ClipboardRecord] {
        try await searchClipboard(query: "", filter: .all, limit: limit)
    }

    public func fetchClipboardItem(id: UUID) async throws -> ClipboardRecord? {
        let handle = try ensureReady()
        let sql = """
        SELECT id, content_type, content_hash, text_content, ocr_text, media_path, thumb_path,
               source_app_id, source_app_name, meta_summary, is_pinned, copy_count, created_at, last_used_at
        FROM clipboard_items
        WHERE id = ?
        LIMIT 1;
        """
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: id.uuidString)
        return collectClipboardRecords(from: stmt).first
    }

    public func fetchClipboardItem(byContentHash contentHash: String) async throws -> ClipboardRecord? {
        let handle = try ensureReady()
        let sql = """
        SELECT id, content_type, content_hash, text_content, ocr_text, media_path, thumb_path,
               source_app_id, source_app_name, meta_summary, is_pinned, copy_count, created_at, last_used_at
        FROM clipboard_items
        WHERE content_hash = ?
        LIMIT 1;
        """
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: contentHash)
        return collectClipboardRecords(from: stmt).first
    }

    public func searchClipboard(query: String, limit: Int = 100) async throws -> [ClipboardRecord] {
        try await searchClipboard(query: query, filter: .all, limit: limit)
    }

    public func searchClipboard(
        query: String,
        filter: ClipboardFilterKind,
        limit: Int = 100
    ) async throws -> [ClipboardRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let handle = try ensureReady()
        let effectiveLimit = Int32(max(1, limit))

        if trimmed.isEmpty {
            let filterClause = Self.filterSQLClause(for: filter, alias: nil)
            let whereSQL = filterClause.isEmpty ? "" : "WHERE \(filterClause)"
            let sql = """
            SELECT id, content_type, content_hash, text_content, ocr_text, media_path, thumb_path,
                   source_app_id, source_app_name, meta_summary, is_pinned, copy_count, created_at, last_used_at
            FROM clipboard_items
            \(whereSQL)
            ORDER BY is_pinned DESC, last_used_at DESC
            LIMIT ?;
            """
            var stmt: OpaquePointer?
            try prepare(sql, on: handle, statement: &stmt)
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, effectiveLimit)
            return collectClipboardRecords(from: stmt)
        }

        // Trigram FTS5 requires >= 3 characters; short 1-2 char queries cleanly fall back to LIKE.
        if trimmed.count < 3 {
            let filterClause = Self.filterSQLClause(for: filter, alias: nil)
            let filterAnd = filterClause.isEmpty ? "" : "AND \(filterClause)"
            let sql = """
            SELECT id, content_type, content_hash, text_content, ocr_text, media_path, thumb_path,
                   source_app_id, source_app_name, meta_summary, is_pinned, copy_count, created_at, last_used_at
            FROM clipboard_items
            WHERE (text_content LIKE ? ESCAPE '\\'
                OR ocr_text LIKE ? ESCAPE '\\'
                OR source_app_name LIKE ? ESCAPE '\\')
            \(filterAnd)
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

        let filterClause = Self.filterSQLClause(for: filter, alias: "c")
        let filterAnd = filterClause.isEmpty ? "" : "AND \(filterClause)"
        let sql = """
        SELECT c.id, c.content_type, c.content_hash, c.text_content, c.ocr_text, c.media_path, c.thumb_path,
               c.source_app_id, c.source_app_name, c.meta_summary, c.is_pinned, c.copy_count, c.created_at, c.last_used_at
        FROM clipboard_items c
        INNER JOIN clipboard_fts f ON f.rowid = c.rowid
        WHERE clipboard_fts MATCH ?
        \(filterAnd)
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
            source_app_id = COALESCE(excluded.source_app_id, clipboard_items.source_app_id),
            source_app_name = CASE WHEN excluded.source_app_name != '' THEN excluded.source_app_name ELSE clipboard_items.source_app_name END,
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

    public func updateClipboardOCRText(id: UUID, ocrText: String) async throws {
        let handle = try ensureReady()
        let sql = "UPDATE clipboard_items SET ocr_text = ? WHERE id = ?;"
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        bindOptionalText(stmt, index: 1, value: ocrText.isEmpty ? nil : ocrText)
        bindText(stmt, index: 2, value: id.uuidString)
        try stepDone(stmt, on: handle)
    }

    public func setClipboardPinned(id: UUID, isPinned: Bool) async throws {
        let handle = try ensureReady()
        let sql = "UPDATE clipboard_items SET is_pinned = ? WHERE id = ?;"
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, isPinned ? 1 : 0)
        bindText(stmt, index: 2, value: id.uuidString)
        try stepDone(stmt, on: handle)
    }

    public func recordClipboardCopyUsage(id: UUID, at date: Date = Date()) async throws -> ClipboardRecord? {
        let handle = try ensureReady()
        let sql = """
        UPDATE clipboard_items
        SET copy_count = copy_count + 1, last_used_at = ?
        WHERE id = ?;
        """
        var stmt: OpaquePointer?
        try prepare(sql, on: handle, statement: &stmt)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, Self.unixMillis(date))
        bindText(stmt, index: 2, value: id.uuidString)
        try stepDone(stmt, on: handle)
        return try await fetchClipboardItem(id: id)
    }

    public func deleteClipboard(ids: [UUID]) async throws {
        guard !ids.isEmpty else { return }
        let handle = try ensureReady()
        let batchSize = 500
        var collectedMediaPaths: [String] = []

        try execute("BEGIN IMMEDIATE TRANSACTION;", on: handle)
        do {
            var offset = 0
            while offset < ids.count {
                let end = min(offset + batchSize, ids.count)
                let batch = Array(ids[offset ..< end])
                let placeholders = Array(repeating: "?", count: batch.count).joined(separator: ",")

                let batchMedia = queryClipboardMediaPaths(
                    sql: "SELECT media_path, thumb_path FROM clipboard_items WHERE id IN (\(placeholders));",
                    bind: { stmt in
                        for (idx, id) in batch.enumerated() {
                            bindText(stmt, index: Int32(idx + 1), value: id.uuidString)
                        }
                    },
                    on: handle
                )
                collectedMediaPaths.append(contentsOf: batchMedia)

                let sql = "DELETE FROM clipboard_items WHERE id IN (\(placeholders));"
                var stmt: OpaquePointer?
                try prepare(sql, on: handle, statement: &stmt)
                defer { sqlite3_finalize(stmt) }
                for (idx, id) in batch.enumerated() {
                    bindText(stmt, index: Int32(idx + 1), value: id.uuidString)
                }
                try stepDone(stmt, on: handle)
                offset = end
            }
            try execute("COMMIT TRANSACTION;", on: handle)
        } catch {
            try? execute("ROLLBACK TRANSACTION;", on: handle)
            throw error
        }
        removeMediaFiles(relativePaths: collectedMediaPaths)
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

    public func saveClipboardMedia(pngData: Data, thumbJPEGData: Data?) async throws -> ClipboardMediaPaths {
        let mediaPath = try saveMedia(data: pngData, subdirectory: "media/clipboard", fileExtension: "png")
        let thumbPath: String?
        if let thumbJPEGData, !thumbJPEGData.isEmpty {
            thumbPath = try saveMedia(data: thumbJPEGData, subdirectory: "media/clipboard", fileExtension: "jpg")
        } else {
            thumbPath = nil
        }
        return ClipboardMediaPaths(mediaRelativePath: mediaPath, thumbRelativePath: thumbPath)
    }

    public func sweepOrphanedClipboardMedia(minimumAgeSeconds: TimeInterval = 30) async throws -> Int {
        let handle = try ensureReady()
        let clipboardDir = baseDirectoryURL.appendingPathComponent("media/clipboard", isDirectory: true)
        let fm = FileManager.default
        guard fm.fileExists(atPath: clipboardDir.path) else { return 0 }

        let referencedPaths = Set(
            queryClipboardMediaPaths(
                sql: "SELECT media_path, thumb_path FROM clipboard_items;",
                bind: { _ in },
                on: handle
            )
        )

        let files = try fm.contentsOfDirectory(
            at: clipboardDir,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey]
        )
        let now = Date()
        var removedCount = 0
        for fileURL in files {
            let relPath = "media/clipboard/\(fileURL.lastPathComponent)"
            guard !referencedPaths.contains(relPath) else { continue }
            if minimumAgeSeconds > 0,
               let modDate = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               now.timeIntervalSince(modDate) < minimumAgeSeconds {
                // Skip freshly written media to eliminate TOCTOU races with concurrent in-flight upserts
                continue
            }
            do {
                try fm.removeItem(at: fileURL)
                removedCount += 1
            } catch {
                AppLogger.storage.error("Failed to sweep orphaned media \(relPath, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        return removedCount
    }

    private static func filterSQLClause(for filter: ClipboardFilterKind, alias: String?) -> String {
        let prefix = alias.map { "\($0)." } ?? ""
        switch filter {
        case .all:
            return ""
        case .image:
            return "\(prefix)content_type = 'image'"
        case .text:
            return "\(prefix)content_type IN ('text', 'rtf')"
        case .codeAndLink:
            return "\(prefix)content_type IN ('code', 'link')"
        case .pinned:
            return "\(prefix)is_pinned = 1"
        }
    }
}
