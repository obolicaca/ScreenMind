# Ticket 02: ClipboardEngine 隐私过滤、内容分类、缩略图与 0.35s 轮询器

Status: resolved

## Answer
Implemented `ClipboardPrivacyFilter`, `ClipboardImageProcessor`, `ClipboardContentClassifier`, `PasteboardReading` (`SystemPasteboardReader`), and `PasteboardPoller` in `ClipboardEngine`. Verified with 4 passing TDD tests in `ClipboardEngineTests` covering privacy types/blacklists, 6 content categories, `<= 160px` JPEG thumbnails, SHA-256 hashing, and self-write loop suppression.
Spec: .scratch/sub-prd-04-super-clipboard/spec.md
Blocked by: 01

## Scope
1. 实现 `ClipboardPrivacyFilter`（敏感粘贴板标记 + 大小写无关 `ignoredBundleIDs` 黑名单 + `com.screenmind.internal` 自写防回环标记）。
2. 实现 `ClipboardContentClassifier`（`image`/`file`/`link`/`code`/`rtf`/`text` 分类、规范摘要、`SHA-256` 去重哈希）与 `ClipboardImageProcessor`（PNG 编码与 `≤ 160px` JPEG 缩略图）。
3. 实现 `PasteboardReading` 接缝与 `PasteboardPoller`（`0.35s` 轮询、`changeCount` 去重、自写忽略与快照捕获）。
4. 在 `ClipboardEngineTests` 中以 TDD 覆盖隐私过滤、分类哈希、图片缩略图与防回环逻辑。
