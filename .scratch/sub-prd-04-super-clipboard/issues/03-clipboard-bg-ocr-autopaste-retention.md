# Ticket 03: 后台串行图片 Vision OCR、自动粘贴权限降级、定时清理与纯逻辑算法

Status: resolved

## Answer
Implemented `BackgroundImageOCRQueue` (`.utility`, serial concurrency 1), `AutoPastePerformer` (internal marker + `AXIsProcessTrusted` + graceful fallback), `ClipboardRetentionScheduler` (+10s startup & 6h periodic), `SuperClipboardLayoutMath`, `ClipboardAIContextBuilder`, and complete `ClipboardService` with multi-subscriber `AsyncStream<ClipboardChangeEvent>`. All 8 `ClipboardEngineTests` pass including real offline Vision OCR of Chinese/English PNG into FTS5 search.
Spec: .scratch/sub-prd-04-super-clipboard/spec.md
Blocked by: 02

## Scope
1. 实现 `BackgroundImageOCRQueue`（`.utility` 优先级、严格单并发 1、受 `clipboardBackgroundImageOCR` 开关控制、调用 `OCRRecognizing.recognizeLocal` 回写 `updateClipboardOCRText` 并广播变更）。
2. 实现 `AutoPastePerformer`（写剪贴板附带 `com.screenmind.internal` 标记、支持 `plainTextOnly`、`AXIsProcessTrusted()` 检测与可注入模拟粘贴接缝、未授权优雅降级 `.copiedFallbackRequiresAccessibility`）。
3. 实现 `ClipboardRetentionScheduler`（启动后延迟 10s + 每 6h 自动清理超期/超量非置顶并清扫孤立磁盘媒体，支持手动触发）。
4. 实现 `SuperClipboardLayoutMath`（`480pt ↔ 960pt` 零跳动防出屏几何）与 `ClipboardAIContextBuilder`（多选 N 条合并为结构化 AI 上下文及单图附件提取），并补全 `ClipboardService` 完整能力与事件流。
5. 在 `ClipboardEngineTests` 中通过 TDD 验证（含注入真实 `OCRService` + 合成中文/英文 PNG 图内识字端到端搜出）。
