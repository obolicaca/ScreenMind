# ScreenMind 数据模型、存储架构与隐私隔离设计（Data Model）

> **状态**：待评审确认  
> **配套文档**：[系统总架构](../ARCHITECTURE.md) · [技术选型](tech-stack.md) · [模块设计](module-design.md)

---

## 1. 数据分类与物理隔离策略

ScreenMind 严格将数据按敏感度与访问特征划分为 **四类物理隔离存储介质**，禁止混存：

| 数据类别 | 存储介质 | 路径 / 标识 | 说明与安全底线 |
| :--- | :--- | :--- | :--- |
| **高敏凭据（Secrets）** | macOS Keychain（`Security.framework`） | Service: `com.screenmind.secrets` | 所有大模型 API Key、搜索 API Key、MCP Token/敏感环境变量；**严禁写入磁盘明文、SQLite、UserDefaults 或日志** |
| **非敏感用户配置** | `UserDefaults` + JSON 配置文件 | `com.screenmind.settings.v1`；`~/Library/Application Support/ScreenMind/mcp-servers.json` | 主题、快捷键、默认导出目录、隐私黑名单、模型名称/Base URL、MCP 非敏感端点配置 |
| **结构化业务数据与索引** | SQLite3（WAL + FTS5） | `~/Library/Application Support/ScreenMind/screenmind.sqlite` | 剪贴板历史、来源元信息、图片 OCR 索引、AI 对话历史、快捷指令 |
| **二进制媒体与用户导出** | 本地文件系统 | 内部缓存：`~/Library/Application Support/ScreenMind/media/`；用户导出：三类可自定义目录 | 剪贴板/AI 附件图片与缩略图由应用托管并自动清理；用户主动导出的截图/录屏/OCR 文本写入用户默认或 `NSSavePanel` 指定目录 |

---

## 2. 实体关系图（ER Diagram）

```mermaid
erDiagram
    CLIPBOARD_ITEMS {
        TEXT id PK "UUID"
        TEXT content_type "text | image | code | link | file | rtf"
        TEXT content_hash UK "SHA-256 去重键"
        TEXT text_content "正文或文件路径"
        TEXT ocr_text "图片后台 Vision OCR 提取文字"
        TEXT media_path "相对 media/ 原图路径"
        TEXT thumb_path "相对 media/ 缩略图路径"
        TEXT source_app_id "来源应用 Bundle ID"
        TEXT source_app_name "来源应用显示名"
        TEXT meta_summary "规格摘要（如 PNG 1320x730 / 158 字符）"
        INTEGER is_pinned "0=普通 1=置顶收藏（免自动清理）"
        INTEGER copy_count "累计复制次数（>=1）"
        INTEGER created_at "首次复制时间 Unix ms"
        INTEGER last_used_at "上次复制/粘贴时间 Unix ms"
    }

    CLIPBOARD_FTS {
        TEXT text_content "FTS5 索引列"
        TEXT ocr_text "FTS5 索引列（图片文字直搜）"
        TEXT source_app_name "FTS5 索引列"
    }

    AI_CONVERSATIONS {
        TEXT id PK "UUID"
        TEXT title "会话标题"
        TEXT provider_id "openai | claude | gemini | openAICompatible | ollama"
        TEXT model_name "如 openai/gpt-4o"
        INTEGER is_pinned "0/1"
        INTEGER created_at "Unix ms"
        INTEGER updated_at "Unix ms"
    }

    AI_MESSAGES {
        TEXT id PK "UUID"
        TEXT conversation_id FK "级联删除"
        TEXT role "system | user | assistant | tool"
        TEXT content "Markdown 正文"
        TEXT attachments_json "JSON 图片/引用元数据"
        TEXT citations_json "JSON 联网搜索来源角标"
        INTEGER created_at "Unix ms"
    }

    AI_PROMPTS {
        TEXT id PK "UUID"
        TEXT name "指令名称"
        TEXT icon "SF Symbol 名称"
        TEXT prompt_body "提示词模板"
        INTEGER sort_order "排序"
        INTEGER is_builtin "0=自定义 1=内置"
    }

    CLIPBOARD_ITEMS ||--|| CLIPBOARD_FTS : "trigger-synced external content"
    AI_CONVERSATIONS ||--o{ AI_MESSAGES : "has many (ON DELETE CASCADE)"
```

---

## 3. SQLite3 + FTS5 完整 Schema（v1 基线）

> 相比早期 `ARCHITECTURE.md` §5.2，补齐了子 PRD 04 所需的 `copy_count`、`meta_summary`，补齐了子 PRD 03 联网引用所需的 `citations_json`，并补充了外挂内容表（external content FTS5）的同步触发器以防索引漂移。

```sql
PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;
PRAGMA synchronous = NORMAL;

-- 1. 剪贴板历史主表
CREATE TABLE IF NOT EXISTS clipboard_items (
    id              TEXT PRIMARY KEY,
    content_type    TEXT NOT NULL,          -- 'text' | 'image' | 'code' | 'link' | 'file' | 'rtf'
    content_hash    TEXT NOT NULL UNIQUE,   -- SHA-256，命中则更新 copy_count & last_used_at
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

-- 2. FTS5 全文检索虚拟表（trigram 分词器对中文无空格词组与英文子串均原生友好）
CREATE VIRTUAL TABLE IF NOT EXISTS clipboard_fts USING fts5(
    text_content,
    ocr_text,
    source_app_name,
    content='clipboard_items',
    content_rowid='rowid',
    tokenize='trigram'
);

-- FTS5 同步触发器（保障主表增删改与倒排索引强一致）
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

-- 3. AI 对话会话表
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

-- 4. AI 消息表
CREATE TABLE IF NOT EXISTS ai_messages (
    id               TEXT PRIMARY KEY,
    conversation_id  TEXT NOT NULL REFERENCES ai_conversations(id) ON DELETE CASCADE,
    role             TEXT NOT NULL,          -- 'system' | 'user' | 'assistant' | 'tool'
    content          TEXT NOT NULL,
    attachments_json TEXT,
    citations_json   TEXT,
    created_at       INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_ai_msg_conv
    ON ai_messages(conversation_id, created_at ASC);

-- 5. 快捷指令表
CREATE TABLE IF NOT EXISTS ai_prompts (
    id          TEXT PRIMARY KEY,
    name        TEXT NOT NULL,
    icon        TEXT NOT NULL,
    prompt_body TEXT NOT NULL,
    sort_order  INTEGER NOT NULL DEFAULT 0,
    is_builtin  INTEGER NOT NULL DEFAULT 0
);
```

> **中文检索说明**：`trigram` 分词器对 ≥ 3 字符的中英文子串均能走 FTS5 毫秒级索引；对于 1–2 字符的极短查询（如搜 `AI` 或 `折角`），`SQLiteStore.searchClipboard` 自动降级走 `LIKE '%q%'`（1,000–3,000 行下耗时 < 3 ms），确保短词与长词 100% 命中。

---

## 4. 数据库迁移策略（Schema Migrations）

采用 SQLite 原生 `PRAGMA user_version` 线性版本号管理，全部迁移逻辑集中于 `ScreenMindStorage/Migrations/`：
1. 应用启动打开数据库连接后，在单一事务内读取 `PRAGMA user_version`；
2. 顺序执行 `version + 1 ... latestVersion` 的幂等 SQL 迁移脚本，每步成功后递增 `PRAGMA user_version`；
3. 若单步迁移失败，立即回滚事务、保留原数据库备份副本（`screenmind.sqlite.bak.<timestamp>`），并向用户弹出可恢复错误提示，避免数据损坏。

---

## 5. 磁盘目录与生命周期管理

```text
~/Library/Application Support/ScreenMind/
├── screenmind.sqlite               # WAL 主库（随 -wal / -shm 自动管理）
├── mcp-servers.json                # 非敏感 MCP 服务器配置（Token 仅存 Keychain）
└── media/
    ├── clipboard/<uuid>.png        # 剪贴板图片原图
    ├── clipboard/<uuid>_thumb.jpg  # 列表行内缩略图（<= 160px 宽）
    └── ai/<uuid>.png               # AI 对话附加截图

~/Library/Caches/ScreenMind/
└── recordings/                     # 录屏中临时原片缓存（导出或丢弃后及时清理）

用户导出目录（可自定义 + 可重置初始默认）
├── ~/Pictures/ScreenMind/          # 截图初始默认保存目录
├── ~/Movies/ScreenMind/            # 录屏与 GIF 初始默认保存目录
└── ~/Documents/ScreenMind/         # OCR 与文本初始默认保存目录
```

### 自动清理机制
- **触发时机**：应用启动后延迟 10 秒执行首次清理，之后每 6 小时后台低优先级执行一次。
- **剪贴板清理规则**：
  - 仅作用于 `is_pinned = 0` 记录；
  - 清理超出保留天数（默认 30 天）或超出最大条数（默认 1,000 条）的旧记录；
  - 事务提交后，扫描 `media/clipboard/` 删除不再被数据库引用的孤立原图与缩略图。
- **录屏临时缓存清理**：启动时清理超过 24 小时的未完成/孤立临时录屏片段；用户在回放工作台点「🗑️ 彻底删除本次录屏」时立即调用 `FileManager.trashItem` 或安全删除。
