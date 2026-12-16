import Foundation

enum SchemaMigration {
    static let latestVersion = 1

    static let v1Statements: [String] = [
        """
        CREATE TABLE IF NOT EXISTS clipboard_items (
            id              TEXT PRIMARY KEY,
            content_type    TEXT NOT NULL,
            content_hash    TEXT NOT NULL UNIQUE,
            text_content    TEXT,
            ocr_text        TEXT,
            media_path      TEXT,
            thumb_path      TEXT,
            source_app_id   TEXT,
            source_app_name TEXT NOT NULL DEFAULT '',
            meta_summary    TEXT NOT NULL DEFAULT '',
            is_pinned       INTEGER NOT NULL DEFAULT 0,
            copy_count      INTEGER NOT NULL DEFAULT 1,
            created_at      INTEGER NOT NULL,
            last_used_at    INTEGER NOT NULL
        );
        """,
        """
        CREATE INDEX IF NOT EXISTS idx_clipboard_sort
            ON clipboard_items(is_pinned DESC, last_used_at DESC);
        """,
        """
        CREATE INDEX IF NOT EXISTS idx_clipboard_type_sort
            ON clipboard_items(content_type, is_pinned DESC, last_used_at DESC);
        """,
        """
        CREATE VIRTUAL TABLE IF NOT EXISTS clipboard_fts USING fts5(
            text_content,
            ocr_text,
            source_app_name,
            content='clipboard_items',
            content_rowid='rowid',
            tokenize='trigram'
        );
        """,
        """
        CREATE TRIGGER IF NOT EXISTS trg_clipboard_ai AFTER INSERT ON clipboard_items BEGIN
            INSERT INTO clipboard_fts(rowid, text_content, ocr_text, source_app_name)
            VALUES (new.rowid, new.text_content, new.ocr_text, new.source_app_name);
        END;
        """,
        """
        CREATE TRIGGER IF NOT EXISTS trg_clipboard_ad AFTER DELETE ON clipboard_items BEGIN
            INSERT INTO clipboard_fts(clipboard_fts, rowid, text_content, ocr_text, source_app_name)
            VALUES ('delete', old.rowid, old.text_content, old.ocr_text, old.source_app_name);
        END;
        """,
        """
        CREATE TRIGGER IF NOT EXISTS trg_clipboard_au AFTER UPDATE OF text_content, ocr_text, source_app_name ON clipboard_items BEGIN
            INSERT INTO clipboard_fts(clipboard_fts, rowid, text_content, ocr_text, source_app_name)
            VALUES ('delete', old.rowid, old.text_content, old.ocr_text, old.source_app_name);
            INSERT INTO clipboard_fts(rowid, text_content, ocr_text, source_app_name)
            VALUES (new.rowid, new.text_content, new.ocr_text, new.source_app_name);
        END;
        """,
        """
        CREATE TABLE IF NOT EXISTS ai_conversations (
            id          TEXT PRIMARY KEY,
            title       TEXT NOT NULL,
            provider_id TEXT NOT NULL,
            model_name  TEXT NOT NULL,
            is_pinned   INTEGER NOT NULL DEFAULT 0,
            created_at  INTEGER NOT NULL,
            updated_at  INTEGER NOT NULL
        );
        """,
        """
        CREATE INDEX IF NOT EXISTS idx_ai_conv_updated
            ON ai_conversations(is_pinned DESC, updated_at DESC);
        """,
        """
        CREATE TABLE IF NOT EXISTS ai_messages (
            id               TEXT PRIMARY KEY,
            conversation_id  TEXT NOT NULL REFERENCES ai_conversations(id) ON DELETE CASCADE,
            role             TEXT NOT NULL,
            content          TEXT NOT NULL,
            attachments_json TEXT,
            citations_json   TEXT,
            created_at       INTEGER NOT NULL
        );
        """,
        """
        CREATE INDEX IF NOT EXISTS idx_ai_msg_conv
            ON ai_messages(conversation_id, created_at ASC);
        """,
        """
        CREATE TABLE IF NOT EXISTS ai_prompts (
            id          TEXT PRIMARY KEY,
            name        TEXT NOT NULL,
            icon        TEXT NOT NULL,
            prompt_body TEXT NOT NULL,
            sort_order  INTEGER NOT NULL DEFAULT 0,
            is_builtin  INTEGER NOT NULL DEFAULT 0
        );
        """
    ]

    static let builtinPrompts: [AIPromptTemplate] = [
        AIPromptTemplate(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111101")!,
            name: "总结要点",
            icon: "list.bullet.rectangle",
            promptBody: "请基于提供的原文与画面内容，提炼核心要点与关键结论，使用清晰的条列结构输出。",
            sortOrder: 1,
            isBuiltin: true
        ),
        AIPromptTemplate(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111102")!,
            name: "解释代码",
            icon: "chevron.left.forwardslash.chevron.right",
            promptBody: "请逐段解释这段代码的核心逻辑、关键数据结构、潜在边界问题与可优化建议。",
            sortOrder: 2,
            isBuiltin: true
        ),
        AIPromptTemplate(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111103")!,
            name: "诊断报错",
            icon: "stethoscope",
            promptBody: "请分析当前报错信息或异常现象的根本原因，按优先级给出排查步骤与可直接执行的修复方案。",
            sortOrder: 3,
            isBuiltin: true
        ),
        AIPromptTemplate(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111104")!,
            name: "提取表格",
            icon: "tablecells",
            promptBody: "请将内容中的结构化字段、指标或对比信息准确提取为规范的 Markdown 表格。",
            sortOrder: 4,
            isBuiltin: true
        )
    ]
}
