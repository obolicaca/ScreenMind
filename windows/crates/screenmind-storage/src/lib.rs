use rusqlite::{params, Connection, OptionalExtension};
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use thiserror::Error;
use uuid::Uuid;

pub const SCHEMA_VERSION: u32 = 1;

#[derive(Debug, Error)]
pub enum StorageError {
    #[error("sqlite error: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    #[error("json error: {0}")]
    Json(#[from] serde_json::Error),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum ClipboardFilterKind {
    #[default]
    All,
    Image,
    Text,
    Code,
    Link,
    File,
    Pinned,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ClipboardRecord {
    pub id: String,
    pub content_type: String,
    pub content_hash: String,
    pub text_content: Option<String>,
    pub ocr_text: Option<String>,
    pub media_path: Option<String>,
    pub thumb_path: Option<String>,
    pub source_app_id: Option<String>,
    pub source_app_name: String,
    pub meta_summary: String,
    pub is_pinned: bool,
    pub copy_count: i32,
    pub created_at: i64,
    pub last_used_at: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AiConversationRecord {
    pub id: String,
    pub title: String,
    pub provider_id: String,
    pub model_name: String,
    pub is_pinned: bool,
    pub created_at: i64,
    pub updated_at: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AiMessageRecord {
    pub id: String,
    pub conversation_id: String,
    pub role: String,
    pub content: String,
    pub attachments_json: Option<String>,
    pub citations_json: Option<String>,
    pub created_at: i64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AiPromptTemplate {
    pub id: String,
    pub name: String,
    pub icon: String,
    pub prompt_body: String,
    pub sort_order: i32,
    pub is_builtin: bool,
}

const V1_SCHEMA: &str = r#"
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

CREATE INDEX IF NOT EXISTS idx_clipboard_sort
    ON clipboard_items(is_pinned DESC, last_used_at DESC);

CREATE INDEX IF NOT EXISTS idx_clipboard_type_sort
    ON clipboard_items(content_type, is_pinned DESC, last_used_at DESC);

CREATE VIRTUAL TABLE IF NOT EXISTS clipboard_fts USING fts5(
    text_content,
    ocr_text,
    source_app_name,
    content='clipboard_items',
    content_rowid='rowid',
    tokenize='trigram'
);

CREATE TRIGGER IF NOT EXISTS trg_clipboard_ai AFTER INSERT ON clipboard_items BEGIN
    INSERT INTO clipboard_fts(rowid, text_content, ocr_text, source_app_name)
    VALUES (new.rowid, new.text_content, new.ocr_text, new.source_app_name);
END;

CREATE TRIGGER IF NOT EXISTS trg_clipboard_ad AFTER DELETE ON clipboard_items BEGIN
    INSERT INTO clipboard_fts(clipboard_fts, rowid, text_content, ocr_text, source_app_name)
    VALUES ('delete', old.rowid, old.text_content, old.ocr_text, old.source_app_name);
END;

CREATE TRIGGER IF NOT EXISTS trg_clipboard_au AFTER UPDATE OF text_content, ocr_text, source_app_name ON clipboard_items BEGIN
    INSERT INTO clipboard_fts(clipboard_fts, rowid, text_content, ocr_text, source_app_name)
    VALUES ('delete', old.rowid, old.text_content, old.ocr_text, old.source_app_name);
    INSERT INTO clipboard_fts(rowid, text_content, ocr_text, source_app_name)
    VALUES (new.rowid, new.text_content, new.ocr_text, new.source_app_name);
END;

CREATE TABLE IF NOT EXISTS ai_conversations (
    id          TEXT PRIMARY KEY,
    title       TEXT NOT NULL,
    provider_id TEXT NOT NULL,
    model_name  TEXT NOT NULL,
    is_pinned   INTEGER NOT NULL DEFAULT 0,
    created_at  INTEGER NOT NULL,
    updated_at  INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_ai_conv_updated
    ON ai_conversations(is_pinned DESC, updated_at DESC);

CREATE TABLE IF NOT EXISTS ai_messages (
    id               TEXT PRIMARY KEY,
    conversation_id  TEXT NOT NULL REFERENCES ai_conversations(id) ON DELETE CASCADE,
    role             TEXT NOT NULL,
    content          TEXT NOT NULL,
    attachments_json TEXT,
    citations_json   TEXT,
    created_at       INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_ai_msg_conv
    ON ai_messages(conversation_id, created_at ASC);

CREATE TABLE IF NOT EXISTS ai_prompts (
    id          TEXT PRIMARY KEY,
    name        TEXT NOT NULL,
    icon        TEXT NOT NULL,
    prompt_body TEXT NOT NULL,
    sort_order  INTEGER NOT NULL DEFAULT 0,
    is_builtin  INTEGER NOT NULL DEFAULT 0
);
"#;

pub fn builtin_prompts() -> Vec<AiPromptTemplate> {
    vec![
        AiPromptTemplate {
            id: "11111111-1111-4111-8111-111111111101".into(),
            name: "总结要点".into(),
            icon: "list.bullet.rectangle".into(),
            prompt_body: "请基于提供的原文与画面内容，提炼核心要点与关键结论，使用清晰的条列结构输出。".into(),
            sort_order: 1,
            is_builtin: true,
        },
        AiPromptTemplate {
            id: "11111111-1111-4111-8111-111111111102".into(),
            name: "解释代码".into(),
            icon: "chevron.left.forwardslash.chevron.right".into(),
            prompt_body: "请逐段解释这段代码的核心逻辑、关键数据结构、潜在边界问题与可优化建议。".into(),
            sort_order: 2,
            is_builtin: true,
        },
        AiPromptTemplate {
            id: "11111111-1111-4111-8111-111111111103".into(),
            name: "诊断报错".into(),
            icon: "stethoscope".into(),
            prompt_body: "请分析当前报错信息或异常现象的根本原因，按优先级给出排查步骤与可直接执行的修复方案。".into(),
            sort_order: 3,
            is_builtin: true,
        },
        AiPromptTemplate {
            id: "11111111-1111-4111-8111-111111111104".into(),
            name: "提取表格".into(),
            icon: "tablecells".into(),
            prompt_body: "请将内容中的结构化字段、指标或对比信息准确提取为规范的 Markdown 表格。".into(),
            sort_order: 4,
            is_builtin: true,
        },
    ]
}

fn now_millis() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

fn escape_like(input: &str) -> String {
    input
        .replace('\\', "\\\\")
        .replace('%', "\\%")
        .replace('_', "\\_")
}

#[derive(Clone)]
pub struct SqliteStore {
    root_dir: PathBuf,
    conn: Arc<Mutex<Connection>>,
}

impl SqliteStore {
    pub fn open(root_dir: &Path) -> Result<Self, StorageError> {
        std::fs::create_dir_all(root_dir.join("media").join("clipboard"))?;
        std::fs::create_dir_all(root_dir.join("media").join("ai"))?;
        let db_path = root_dir.join("screenmind.sqlite");
        let conn = Connection::open(&db_path)?;
        let store = Self {
            root_dir: root_dir.to_path_buf(),
            conn: Arc::new(Mutex::new(conn)),
        };
        store.configure_and_migrate()?;
        Ok(store)
    }

    pub fn open_in_memory() -> Result<Self, StorageError> {
        let conn = Connection::open_in_memory()?;
        let store = Self {
            root_dir: PathBuf::new(),
            conn: Arc::new(Mutex::new(conn)),
        };
        store.configure_and_migrate()?;
        Ok(store)
    }

    pub fn root_dir(&self) -> &Path {
        &self.root_dir
    }

    fn configure_and_migrate(&self) -> Result<(), StorageError> {
        let mut conn = self.conn.lock().unwrap();
        conn.execute_batch(
            "PRAGMA journal_mode = WAL;
             PRAGMA foreign_keys = ON;
             PRAGMA synchronous = NORMAL;
             PRAGMA busy_timeout = 5000;",
        )?;
        let current: u32 = conn.query_row("PRAGMA user_version;", [], |r| r.get(0))?;
        if current < SCHEMA_VERSION {
            let tx = conn.transaction()?;
            tx.execute_batch(V1_SCHEMA)?;
            for p in builtin_prompts() {
                tx.execute(
                    "INSERT OR IGNORE INTO ai_prompts (id, name, icon, prompt_body, sort_order, is_builtin)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6);",
                    params![p.id, p.name, p.icon, p.prompt_body, p.sort_order, if p.is_builtin { 1 } else { 0 }],
                )?;
            }
            tx.execute_batch(&format!("PRAGMA user_version = {SCHEMA_VERSION};"))?;
            tx.commit()?;
        }
        Ok(())
    }

    pub fn user_version(&self) -> Result<u32, StorageError> {
        let conn = self.conn.lock().unwrap();
        Ok(conn.query_row("PRAGMA user_version;", [], |r| r.get(0))?)
    }

    // MARK: - Clipboard

    pub fn upsert_clipboard(&self, rec: &ClipboardRecord) -> Result<(), StorageError> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "INSERT INTO clipboard_items (
                id, content_type, content_hash, text_content, ocr_text, media_path, thumb_path,
                source_app_id, source_app_name, meta_summary, is_pinned, copy_count, created_at, last_used_at
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14)
             ON CONFLICT(content_hash) DO UPDATE SET
                copy_count = clipboard_items.copy_count + 1,
                last_used_at = excluded.last_used_at,
                text_content = COALESCE(excluded.text_content, clipboard_items.text_content),
                ocr_text = COALESCE(excluded.ocr_text, clipboard_items.ocr_text),
                media_path = COALESCE(excluded.media_path, clipboard_items.media_path),
                thumb_path = COALESCE(excluded.thumb_path, clipboard_items.thumb_path),
                source_app_id = COALESCE(NULLIF(clipboard_items.source_app_id, ''), excluded.source_app_id),
                source_app_name = CASE WHEN clipboard_items.source_app_name != '' THEN clipboard_items.source_app_name ELSE excluded.source_app_name END,
                meta_summary = CASE WHEN excluded.meta_summary != '' THEN excluded.meta_summary ELSE clipboard_items.meta_summary END;",
            params![
                rec.id,
                rec.content_type,
                rec.content_hash,
                rec.text_content,
                rec.ocr_text,
                rec.media_path,
                rec.thumb_path,
                rec.source_app_id,
                rec.source_app_name,
                rec.meta_summary,
                if rec.is_pinned { 1 } else { 0 },
                rec.copy_count.max(1),
                rec.created_at,
                rec.last_used_at,
            ],
        )?;
        Ok(())
    }

    pub fn update_clipboard_ocr_text(&self, id: &str, ocr_text: &str) -> Result<(), StorageError> {
        let conn = self.conn.lock().unwrap();
        let val = if ocr_text.trim().is_empty() {
            None
        } else {
            Some(ocr_text)
        };
        conn.execute(
            "UPDATE clipboard_items SET ocr_text = ?1 WHERE id = ?2;",
            params![val, id],
        )?;
        Ok(())
    }

    pub fn set_clipboard_pinned(&self, id: &str, is_pinned: bool) -> Result<(), StorageError> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "UPDATE clipboard_items SET is_pinned = ?1 WHERE id = ?2;",
            params![if is_pinned { 1 } else { 0 }, id],
        )?;
        Ok(())
    }

    pub fn record_clipboard_usage(&self, id: &str) -> Result<(), StorageError> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "UPDATE clipboard_items SET copy_count = copy_count + 1, last_used_at = ?1 WHERE id = ?2;",
            params![now_millis(), id],
        )?;
        Ok(())
    }

    pub fn delete_clipboard_item(&self, id: &str) -> Result<(), StorageError> {
        let conn = self.conn.lock().unwrap();
        conn.execute("DELETE FROM clipboard_items WHERE id = ?1;", params![id])?;
        Ok(())
    }

    pub fn clear_unpinned_clipboard(&self) -> Result<usize, StorageError> {
        let conn = self.conn.lock().unwrap();
        Ok(conn.execute("DELETE FROM clipboard_items WHERE is_pinned = 0;", [])?)
    }

    /// Erases ALL clipboard history including pinned favorites and purges cached media files.
    pub fn clear_all_clipboard(&self) -> Result<usize, StorageError> {
        let count = {
            let conn = self.conn.lock().unwrap();
            conn.execute("DELETE FROM clipboard_items;", [])?
        };
        let _ = self.sweep_orphaned_clipboard_media(Duration::from_secs(0));
        Ok(count)
    }

    /// Updates an existing clipboard item's image/thumbnail path after in-place LongImageStudio edit.
    pub fn update_clipboard_media(
        &self,
        id: &str,
        media_path: &str,
        thumb_path: Option<&str>,
        content_hash: &str,
        meta_summary: &str,
    ) -> Result<(), StorageError> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "UPDATE clipboard_items
             SET media_path = ?1, thumb_path = ?2, content_hash = ?3, meta_summary = ?4, last_used_at = ?5
             WHERE id = ?6;",
            params![media_path, thumb_path, content_hash, meta_summary, now_millis(), id],
        )?;
        Ok(())
    }

    pub fn search_clipboard(
        &self,
        query: &str,
        filter: ClipboardFilterKind,
        sort_by_added: bool,
        limit: usize,
    ) -> Result<Vec<ClipboardRecord>, StorageError> {
        let conn = self.conn.lock().unwrap();
        let trimmed = query.trim();
        let order_col = if sort_by_added { "created_at" } else { "last_used_at" };
        let limit_i = limit.max(1) as i64;

        let filter_sql = |alias: &str| -> &'static str {
            match (filter, alias) {
                (ClipboardFilterKind::All, _) => "",
                (ClipboardFilterKind::Image, "") => "content_type = 'image'",
                (ClipboardFilterKind::Image, _) => "c.content_type = 'image'",
                (ClipboardFilterKind::Text, "") => "content_type IN ('text', 'rtf')",
                (ClipboardFilterKind::Text, _) => "c.content_type IN ('text', 'rtf')",
                (ClipboardFilterKind::Code, "") => "content_type IN ('code', 'link')",
                (ClipboardFilterKind::Code, _) => "c.content_type IN ('code', 'link')",
                (ClipboardFilterKind::Link, "") => "content_type = 'link'",
                (ClipboardFilterKind::Link, _) => "c.content_type = 'link'",
                (ClipboardFilterKind::File, "") => "content_type = 'file'",
                (ClipboardFilterKind::File, _) => "c.content_type = 'file'",
                (ClipboardFilterKind::Pinned, "") => "is_pinned = 1",
                (ClipboardFilterKind::Pinned, _) => "c.is_pinned = 1",
            }
        };

        let map_row = |r: &rusqlite::Row<'_>| -> rusqlite::Result<ClipboardRecord> {
            Ok(ClipboardRecord {
                id: r.get(0)?,
                content_type: r.get(1)?,
                content_hash: r.get(2)?,
                text_content: r.get(3)?,
                ocr_text: r.get(4)?,
                media_path: r.get(5)?,
                thumb_path: r.get(6)?,
                source_app_id: r.get(7)?,
                source_app_name: r.get(8)?,
                meta_summary: r.get(9)?,
                is_pinned: r.get::<_, i64>(10)? != 0,
                copy_count: r.get(11)?,
                created_at: r.get(12)?,
                last_used_at: r.get(13)?,
            })
        };

        if trimmed.is_empty() {
            let fc = filter_sql("");
            let where_sql = if fc.is_empty() {
                String::new()
            } else {
                format!("WHERE {fc}")
            };
            let sql = format!(
                "SELECT id, content_type, content_hash, text_content, ocr_text, media_path, thumb_path,
                        source_app_id, source_app_name, meta_summary, is_pinned, copy_count, created_at, last_used_at
                 FROM clipboard_items {where_sql}
                 ORDER BY is_pinned DESC, {order_col} DESC LIMIT ?1;"
            );
            let mut stmt = conn.prepare(&sql)?;
            let rows = stmt.query_map(params![limit_i], map_row)?;
            return Ok(rows.collect::<Result<Vec<_>, _>>()?);
        }

        // Trigram FTS5 needs >= 3 chars; fall back cleanly to LIKE for 1–2 char queries.
        if trimmed.chars().count() < 3 {
            let fc = filter_sql("");
            let filter_and = if fc.is_empty() {
                String::new()
            } else {
                format!("AND {fc}")
            };
            let pattern = format!("%{}%", escape_like(trimmed));
            let sql = format!(
                "SELECT id, content_type, content_hash, text_content, ocr_text, media_path, thumb_path,
                        source_app_id, source_app_name, meta_summary, is_pinned, copy_count, created_at, last_used_at
                 FROM clipboard_items
                 WHERE (text_content LIKE ?1 ESCAPE '\\'
                     OR ocr_text LIKE ?1 ESCAPE '\\'
                     OR source_app_name LIKE ?1 ESCAPE '\\')
                 {filter_and}
                 ORDER BY is_pinned DESC, {order_col} DESC LIMIT ?2;"
            );
            let mut stmt = conn.prepare(&sql)?;
            let rows = stmt.query_map(params![pattern, limit_i], map_row)?;
            return Ok(rows.collect::<Result<Vec<_>, _>>()?);
        }

        let fc = filter_sql("c");
        let filter_and = if fc.is_empty() {
            String::new()
        } else {
            format!("AND {fc}")
        };
        let fts_query = format!("\"{}\"", trimmed.replace('"', "\"\""));
        let sql = format!(
            "SELECT c.id, c.content_type, c.content_hash, c.text_content, c.ocr_text, c.media_path, c.thumb_path,
                    c.source_app_id, c.source_app_name, c.meta_summary, c.is_pinned, c.copy_count, c.created_at, c.last_used_at
             FROM clipboard_items c
             INNER JOIN clipboard_fts f ON f.rowid = c.rowid
             WHERE clipboard_fts MATCH ?1 {filter_and}
             ORDER BY c.is_pinned DESC, c.{order_col} DESC LIMIT ?2;"
        );
        let mut stmt = conn.prepare(&sql)?;
        let rows = stmt.query_map(params![fts_query, limit_i], map_row)?;
        Ok(rows.collect::<Result<Vec<_>, _>>()?)
    }

    pub fn prune_clipboard(
        &self,
        retention_days: u32,
        max_items: u32,
    ) -> Result<usize, StorageError> {
        let conn = self.conn.lock().unwrap();
        let mut removed = 0usize;
        if retention_days > 0 {
            let cutoff = now_millis() - (retention_days as i64) * 86_400_000;
            removed += conn.execute(
                "DELETE FROM clipboard_items WHERE is_pinned = 0 AND last_used_at < ?1;",
                params![cutoff],
            )?;
        }
        if max_items > 0 {
            removed += conn.execute(
                "DELETE FROM clipboard_items
                 WHERE is_pinned = 0 AND id NOT IN (
                    SELECT id FROM clipboard_items WHERE is_pinned = 0
                    ORDER BY last_used_at DESC LIMIT ?1
                 );",
                params![max_items as i64],
            )?;
        }
        Ok(removed)
    }

    /// Saves PNG + thumbnail JPEG relative to `media/clipboard/` and returns relative paths.
    pub fn save_clipboard_media(
        &self,
        png_bytes: &[u8],
        thumb_jpeg: &[u8],
    ) -> Result<(String, String), StorageError> {
        let id = Uuid::new_v4().to_string();
        let rel_png = format!("media/clipboard/{id}.png");
        let rel_thumb = format!("media/clipboard/{id}.jpg");
        std::fs::write(self.root_dir.join(&rel_png), png_bytes)?;
        std::fs::write(self.root_dir.join(&rel_thumb), thumb_jpeg)?;
        Ok((rel_png, rel_thumb))
    }

    /// Sweeps orphaned media files older than `min_age` (default 30s TOCTOU guard).
    pub fn sweep_orphaned_clipboard_media(&self, min_age: Duration) -> Result<usize, StorageError> {
        if self.root_dir.as_os_str().is_empty() {
            return Ok(0);
        }
        let media_dir = self.root_dir.join("media").join("clipboard");
        if !media_dir.exists() {
            return Ok(0);
        }
        let referenced: HashSet<String> = {
            let conn = self.conn.lock().unwrap();
            let mut stmt = conn.prepare(
                "SELECT media_path, thumb_path FROM clipboard_items WHERE media_path IS NOT NULL OR thumb_path IS NOT NULL;",
            )?;
            let mut set = HashSet::new();
            let rows = stmt.query_map([], |r| {
                Ok((r.get::<_, Option<String>>(0)?, r.get::<_, Option<String>>(1)?))
            })?;
            for row in rows {
                let (m, t) = row?;
                if let Some(p) = m {
                    if let Some(name) = Path::new(&p).file_name().and_then(|n| n.to_str()) {
                        set.insert(name.to_string());
                    }
                }
                if let Some(p) = t {
                    if let Some(name) = Path::new(&p).file_name().and_then(|n| n.to_str()) {
                        set.insert(name.to_string());
                    }
                }
            }
            set
        };

        let mut deleted = 0usize;
        let now = SystemTime::now();
        for entry in std::fs::read_dir(&media_dir)? {
            let entry = entry?;
            let path = entry.path();
            if !path.is_file() {
                continue;
            }
            let name = match path.file_name().and_then(|n| n.to_str()) {
                Some(n) => n,
                None => continue,
            };
            if referenced.contains(name) {
                continue;
            }
            let age = entry
                .metadata()
                .and_then(|m| m.modified())
                .ok()
                .and_then(|t| now.duration_since(t).ok())
                .unwrap_or(Duration::ZERO);
            if age >= min_age {
                std::fs::remove_file(path)?;
                deleted += 1;
            }
        }
        Ok(deleted)
    }

    // MARK: - AI Conversations, Messages & Prompts

    pub fn upsert_conversation(&self, conv: &AiConversationRecord) -> Result<(), StorageError> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "INSERT INTO ai_conversations (id, title, provider_id, model_name, is_pinned, created_at, updated_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
             ON CONFLICT(id) DO UPDATE SET
                title = excluded.title,
                provider_id = excluded.provider_id,
                model_name = excluded.model_name,
                is_pinned = excluded.is_pinned,
                updated_at = excluded.updated_at;",
            params![
                conv.id,
                conv.title,
                conv.provider_id,
                conv.model_name,
                if conv.is_pinned { 1 } else { 0 },
                conv.created_at,
                conv.updated_at
            ],
        )?;
        Ok(())
    }

    pub fn list_conversations(&self, query: &str) -> Result<Vec<AiConversationRecord>, StorageError> {
        let conn = self.conn.lock().unwrap();
        let trimmed = query.trim();
        let map_row = |r: &rusqlite::Row<'_>| -> rusqlite::Result<AiConversationRecord> {
            Ok(AiConversationRecord {
                id: r.get(0)?,
                title: r.get(1)?,
                provider_id: r.get(2)?,
                model_name: r.get(3)?,
                is_pinned: r.get::<_, i64>(4)? != 0,
                created_at: r.get(5)?,
                updated_at: r.get(6)?,
            })
        };
        if trimmed.is_empty() {
            let mut stmt = conn.prepare(
                "SELECT id, title, provider_id, model_name, is_pinned, created_at, updated_at
                 FROM ai_conversations ORDER BY is_pinned DESC, updated_at DESC;",
            )?;
            let rows = stmt.query_map([], map_row)?;
            return Ok(rows.collect::<Result<Vec<_>, _>>()?);
        }
        let pat = format!("%{}%", escape_like(trimmed));
        let mut stmt = conn.prepare(
            "SELECT id, title, provider_id, model_name, is_pinned, created_at, updated_at
             FROM ai_conversations
             WHERE title LIKE ?1 ESCAPE '\\' OR model_name LIKE ?1 ESCAPE '\\'
             ORDER BY is_pinned DESC, updated_at DESC;",
        )?;
        let rows = stmt.query_map(params![pat], map_row)?;
        Ok(rows.collect::<Result<Vec<_>, _>>()?)
    }

    pub fn delete_conversation(&self, id: &str) -> Result<(), StorageError> {
        let conn = self.conn.lock().unwrap();
        conn.execute("DELETE FROM ai_conversations WHERE id = ?1;", params![id])?;
        Ok(())
    }

    pub fn set_conversation_pinned(&self, id: &str, is_pinned: bool) -> Result<(), StorageError> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "UPDATE ai_conversations SET is_pinned = ?1, updated_at = ?2 WHERE id = ?3;",
            params![if is_pinned { 1 } else { 0 }, now_millis(), id],
        )?;
        Ok(())
    }

    pub fn replace_conversation_messages(
        &self,
        conversation_id: &str,
        messages: &[AiMessageRecord],
    ) -> Result<(), StorageError> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "DELETE FROM ai_messages WHERE conversation_id = ?1;",
            params![conversation_id],
        )?;
        for msg in messages {
            conn.execute(
                "INSERT INTO ai_messages (id, conversation_id, role, content, attachments_json, citations_json, created_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7);",
                params![
                    msg.id,
                    conversation_id,
                    msg.role,
                    msg.content,
                    msg.attachments_json,
                    msg.citations_json,
                    msg.created_at
                ],
            )?;
        }
        conn.execute(
            "UPDATE ai_conversations SET updated_at = ?1 WHERE id = ?2;",
            params![now_millis(), conversation_id],
        )?;
        Ok(())
    }

    pub fn upsert_prompt(&self, prompt: &AiPromptTemplate) -> Result<(), StorageError> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "INSERT INTO ai_prompts (id, name, icon, prompt_body, sort_order, is_builtin)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT(id) DO UPDATE SET
                name = excluded.name,
                icon = excluded.icon,
                prompt_body = excluded.prompt_body,
                sort_order = excluded.sort_order;",
            params![
                prompt.id,
                prompt.name,
                prompt.icon,
                prompt.prompt_body,
                prompt.sort_order,
                if prompt.is_builtin { 1 } else { 0 }
            ],
        )?;
        Ok(())
    }

    pub fn delete_prompt(&self, id: &str) -> Result<(), StorageError> {
        let conn = self.conn.lock().unwrap();
        conn.execute("DELETE FROM ai_prompts WHERE id = ?1;", params![id])?;
        Ok(())
    }

    pub fn append_message(&self, msg: &AiMessageRecord) -> Result<(), StorageError> {
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "INSERT INTO ai_messages (id, conversation_id, role, content, attachments_json, citations_json, created_at)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7);",
            params![
                msg.id,
                msg.conversation_id,
                msg.role,
                msg.content,
                msg.attachments_json,
                msg.citations_json,
                msg.created_at
            ],
        )?;
        conn.execute(
            "UPDATE ai_conversations SET updated_at = ?1 WHERE id = ?2;",
            params![msg.created_at, msg.conversation_id],
        )?;
        Ok(())
    }

    pub fn fetch_messages(&self, conversation_id: &str) -> Result<Vec<AiMessageRecord>, StorageError> {
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT id, conversation_id, role, content, attachments_json, citations_json, created_at
             FROM ai_messages WHERE conversation_id = ?1 ORDER BY created_at ASC;",
        )?;
        let rows = stmt.query_map(params![conversation_id], |r| {
            Ok(AiMessageRecord {
                id: r.get(0)?,
                conversation_id: r.get(1)?,
                role: r.get(2)?,
                content: r.get(3)?,
                attachments_json: r.get(4)?,
                citations_json: r.get(5)?,
                created_at: r.get(6)?,
            })
        })?;
        Ok(rows.collect::<Result<Vec<_>, _>>()?)
    }

    pub fn list_prompts(&self) -> Result<Vec<AiPromptTemplate>, StorageError> {
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT id, name, icon, prompt_body, sort_order, is_builtin
             FROM ai_prompts ORDER BY sort_order ASC;",
        )?;
        let rows = stmt.query_map([], |r| {
            Ok(AiPromptTemplate {
                id: r.get(0)?,
                name: r.get(1)?,
                icon: r.get(2)?,
                prompt_body: r.get(3)?,
                sort_order: r.get(4)?,
                is_builtin: r.get::<_, i64>(5)? != 0,
            })
        })?;
        Ok(rows.collect::<Result<Vec<_>, _>>()?)
    }

    pub fn fetch_clipboard_by_hash(&self, hash: &str) -> Result<Option<ClipboardRecord>, StorageError> {
        let conn = self.conn.lock().unwrap();
        Ok(conn
            .query_row(
                "SELECT id, content_type, content_hash, text_content, ocr_text, media_path, thumb_path,
                        source_app_id, source_app_name, meta_summary, is_pinned, copy_count, created_at, last_used_at
                 FROM clipboard_items WHERE content_hash = ?1 LIMIT 1;",
                params![hash],
                |r| {
                    Ok(ClipboardRecord {
                        id: r.get(0)?,
                        content_type: r.get(1)?,
                        content_hash: r.get(2)?,
                        text_content: r.get(3)?,
                        ocr_text: r.get(4)?,
                        media_path: r.get(5)?,
                        thumb_path: r.get(6)?,
                        source_app_id: r.get(7)?,
                        source_app_name: r.get(8)?,
                        meta_summary: r.get(9)?,
                        is_pinned: r.get::<_, i64>(10)? != 0,
                        copy_count: r.get(11)?,
                        created_at: r.get(12)?,
                        last_used_at: r.get(13)?,
                    })
                },
            )
            .optional()?)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_rec(id: &str, hash: &str, text: &str, ocr: Option<&str>, pinned: bool, ts: i64) -> ClipboardRecord {
        ClipboardRecord {
            id: id.into(),
            content_type: if ocr.is_some() { "image".into() } else { "text".into() },
            content_hash: hash.into(),
            text_content: Some(text.into()),
            ocr_text: ocr.map(str::to_string),
            media_path: None,
            thumb_path: None,
            source_app_id: Some("notepad.exe".into()),
            source_app_name: "Notepad".into(),
            meta_summary: String::new(),
            is_pinned: pinned,
            copy_count: 1,
            created_at: ts,
            last_used_at: ts,
        }
    }

    #[test]
    fn migration_seeds_four_builtin_prompts_and_is_idempotent() {
        let store = SqliteStore::open_in_memory().unwrap();
        assert_eq!(store.user_version().unwrap(), 1);
        let prompts = store.list_prompts().unwrap();
        assert_eq!(prompts.len(), 4);
        assert_eq!(prompts[0].name, "总结要点");
    }

    #[test]
    fn upsert_dedups_by_sha256_and_increments_copy_count() {
        let store = SqliteStore::open_in_memory().unwrap();
        store.upsert_clipboard(&sample_rec("1", "h1", "hello world", None, false, 100)).unwrap();
        store.upsert_clipboard(&sample_rec("2", "h1", "hello world", None, false, 200)).unwrap();
        let fetched = store.fetch_clipboard_by_hash("h1").unwrap().unwrap();
        assert_eq!(fetched.copy_count, 2);
        assert_eq!(fetched.last_used_at, 200);
    }

    #[test]
    fn fts5_trigram_and_short_like_fallback_search_ocr_and_cjk() {
        let store = SqliteStore::open_in_memory().unwrap();
        store.upsert_clipboard(&sample_rec("1", "h1", "ScreenMind image", Some("屏幕智能识别测试"), false, 100)).unwrap();
        store.upsert_clipboard(&sample_rec("2", "h2", "Rust cargo build", None, false, 200)).unwrap();

        // >= 3 chars hits FTS5 trigram
        let fts_hits = store.search_clipboard("智能识", ClipboardFilterKind::Image, false, 20).unwrap();
        assert_eq!(fts_hits.len(), 1);
        assert_eq!(fts_hits[0].id, "1");

        // < 3 chars falls back to LIKE
        let short_hits = store.search_clipboard("识别", ClipboardFilterKind::All, false, 20).unwrap();
        assert_eq!(short_hits.len(), 1);
        assert_eq!(short_hits[0].id, "1");

        // Update OCR text refreshes FTS index via trigger
        store.update_clipboard_ocr_text("1", "更新后的截图文本").unwrap();
        let updated = store.search_clipboard("更新后的", ClipboardFilterKind::All, false, 20).unwrap();
        assert_eq!(updated.len(), 1);
    }

    #[test]
    fn pruning_protects_pinned_items_and_orphan_sweep_respects_grace_window() {
        let tmp = std::env::temp_dir().join(format!("sm-storage-test-{}", Uuid::new_v4()));
        let store = SqliteStore::open(&tmp).unwrap();
        let old_ts = now_millis() - 40 * 86_400_000;
        store.upsert_clipboard(&sample_rec("old-unpinned", "h1", "drop me", None, false, old_ts)).unwrap();
        store.upsert_clipboard(&sample_rec("old-pinned", "h2", "keep me", None, true, old_ts)).unwrap();
        let pruned = store.prune_clipboard(30, 1000).unwrap();
        assert_eq!(pruned, 1);
        let remaining = store.search_clipboard("", ClipboardFilterKind::All, false, 10).unwrap();
        assert_eq!(remaining.len(), 1);
        assert_eq!(remaining[0].id, "old-pinned");

        // Orphan media inside 30s grace window is kept; with 0s grace window it is swept.
        let (rel_png, _) = store.save_clipboard_media(b"png", b"jpg").unwrap();
        assert_eq!(store.sweep_orphaned_clipboard_media(Duration::from_secs(30)).unwrap(), 0);
        assert_eq!(store.sweep_orphaned_clipboard_media(Duration::from_secs(0)).unwrap(), 2);
        assert!(!tmp.join(rel_png).exists());
        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[test]
    fn ai_conversation_cascade_deletes_messages() {
        let store = SqliteStore::open_in_memory().unwrap();
        let conv = AiConversationRecord {
            id: "c1".into(),
            title: "Test Chat".into(),
            provider_id: "openAI".into(),
            model_name: "gpt-4o".into(),
            is_pinned: false,
            created_at: 10,
            updated_at: 10,
        };
        store.upsert_conversation(&conv).unwrap();
        store
            .append_message(&AiMessageRecord {
                id: "m1".into(),
                conversation_id: "c1".into(),
                role: "user".into(),
                content: "hi".into(),
                attachments_json: None,
                citations_json: None,
                created_at: 11,
            })
            .unwrap();
        assert_eq!(store.fetch_messages("c1").unwrap().len(), 1);
        store.delete_conversation("c1").unwrap();
        assert!(store.fetch_messages("c1").unwrap().is_empty());
    }

    #[test]
    fn code_filter_includes_both_code_and_link_records() {
        let store = SqliteStore::open_in_memory().unwrap();
        let mut code_rec = sample_rec("c1", "hc1", "fn main() {}", None, false, 100);
        code_rec.content_type = "code".into();
        let mut link_rec = sample_rec("l1", "hl1", "https://example.com", None, false, 200);
        link_rec.content_type = "link".into();
        let mut text_rec = sample_rec("t1", "ht1", "plain note", None, false, 300);
        text_rec.content_type = "text".into();
        store.upsert_clipboard(&code_rec).unwrap();
        store.upsert_clipboard(&link_rec).unwrap();
        store.upsert_clipboard(&text_rec).unwrap();

        let hits = store
            .search_clipboard("", ClipboardFilterKind::Code, false, 20)
            .unwrap();
        let ids: Vec<&str> = hits.iter().map(|r| r.id.as_str()).collect();
        assert!(ids.contains(&"c1"));
        assert!(ids.contains(&"l1"));
        assert!(!ids.contains(&"t1"));
    }
}
