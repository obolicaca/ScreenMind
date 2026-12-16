# Ticket 01: ScreenMindStorage 剪贴板扩展与 ClipboardEngineTests 目标注册

Status: resolved

## Answer
Extended `StorageManaging` & `SQLiteStore` (`SQLiteStore+Clipboard.swift`) with `ClipboardFilterKind`, `fetchClipboardItem(id:)`, `fetchClipboardItem(byContentHash:)`, filtered `searchClipboard`, `updateClipboardOCRText`, `setClipboardPinned`, `recordClipboardCopyUsage`, `saveClipboardMedia`, and `sweepOrphanedClipboardMedia`; registered `ClipboardEngineTests` and linked Apple frameworks in `Package.swift`. All 90 tests pass via `./scripts/test.sh`.
Spec: .scratch/sub-prd-04-super-clipboard/spec.md
Blocked by: none

## Scope
1. 在 `Package.swift` 中为 `ClipboardEngine` 链接 `AppKit`、`ApplicationServices`、`CoreGraphics`、`ImageIO`、`UniformTypeIdentifiers`，并注册 `ClipboardEngineTests` 测试目标。
2. 扩展 `ScreenMindStorage`（`StorageModels`、`StorageManaging`、`SQLiteStore`）：
   - `ClipboardFilterKind`（`all` / `image` / `text` / `codeAndLink` / `pinned`）；
   - `fetchClipboardItem(id:)`；
   - `searchClipboard(query:filter:limit:)`（保留旧重载兼容）；
   - `updateClipboardOCRText(id:ocrText:)`（触发 `trg_clipboard_au` 更新 `clipboard_fts`）；
   - `setClipboardPinned(id:isPinned:)`；
   - `recordClipboardCopyUsage(id:at:)`（原子累加 `copy_count` 并更新 `last_used_at`）；
   - `saveClipboardMedia(pngData:thumbJPEGData:)`；
   - `sweepOrphanedClipboardMedia()`。
3. 在 `ScreenMindStorageTests` 以 TDD 红绿循环覆盖以上所有扩展接缝。
