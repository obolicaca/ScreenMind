# Issue 01: Core Extensions, DEBUG LocalProxy Isolation & SQLite3 WAL v1 Storage

Status: ready-for-agent
Spec: .scratch/sub-prd-03-ocr-ai-mcp/spec.md
Blocked by: none

## Scope
- `Package.swift`: Link `Vision` and `CoreGraphics` / `ImageIO` for `OCREngine`; ensure test targets (`ScreenMindStorageTests`, `OCREngineTests`, `AIEngineTests`) have `ScreenMindCore` / `ScreenMindStorage` dependencies as needed.
- `ScreenMindCore`:
  - `AppSettings.swift`: Isolate local LocalProxy defaults (`http://127.0.0.1:8000/v1`, `openai/gpt-4o`) behind `#if DEBUG` (ADR-0004), keeping `Release` defaults blank/neutral; add `searxngBaseURL`, `customSearchEngines: [CustomSearchEngineTemplate]`, `defaultTranslateSourceLanguage`, `defaultTranslateTargetLanguage`, `aiWebSearchEnabledByDefault`, `enabledMCPServerNames`, `splitWindowRatio`, `splitWindowWidth`, `splitWindowHeight`. Ensure backwards-compatible `Decodable` decoding so existing saved `UserDefaults` JSON decodes seamlessly!
  - `KeychainStore.swift`: Add `SecretKey.mcpEnvSecret(serverName: String, keyName: String)` while preserving `mcpToken(serverName:)`.
  - `ScreenMindError.swift`: Add structured errors for `ocrFailed(String)`, `aiConfigurationMissing(String)`, `aiNetworkFailed(String)`, `aiStreamParseFailed(String)`, `webSearchFailed(String)`, `mcpConnectionFailed(String)`, `mcpToolExecutionFailed(String)`.
- `ScreenMindStorage`:
  - Implement full SQLite3 C API WAL engine (`PRAGMA journal_mode = WAL`, `PRAGMA foreign_keys = ON`, `PRAGMA synchronous = NORMAL`) + `PRAGMA user_version` v1 linear migration creating `clipboard_items`, `clipboard_fts` (`trigram`) + 3 sync triggers, `ai_conversations`, `ai_messages`, `ai_prompts` + 4 built-in prompt seeds (总结要点 / 解释代码 / 诊断报错 / 提取表格).
  - Add DTOs (`AIConversationRecord`, `AIMessageRecord`, `AIMessageAttachmentMetadata`, `AICitationRecord`, `AIPromptTemplate`) and full `StorageManaging` CRUD methods for AI conversations, messages, prompts, recent clipboard queries, and `media/ai/` image attachment storage + cascade cleanup.
- `ClipboardEngine`: Persist `ingestCapturedImage` into `SQLiteStore` so newly captured screenshots appear immediately in the right-pane recent-5 clipboard reference popover.

## Testing Seam (TDD)
- `ScreenMindCoreTests`: `#if DEBUG` vs `AppSettings` decode backward-compatibility, custom search templates, Keychain MCP env secret key naming.
- `ScreenMindStorageTests`: Temporary SQLite DB migration (`user_version == 1`, WAL enabled), built-in prompt seeds, AI conversation/message CRUD + `ON DELETE CASCADE`, `media/ai/` file save/cleanup, clipboard upsert dedup (`copy_count` increment) & FTS5 + short-query `LIKE` fallback search.
