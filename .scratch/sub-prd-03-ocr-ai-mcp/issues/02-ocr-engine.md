# Issue 02: Apple Vision Offline OCR Engine & Text Processing Pipeline

Status: ready-for-agent
Spec: .scratch/sub-prd-03-ocr-ai-mcp/spec.md
Blocked by: 01

## Scope
- `OCREngine`:
  - Remove `recognizeWithVLM` from `OCRRecognizing` / `OCRService` so `OCREngine` remains 100% offline with zero network coupling (ADR-0003).
  - Implement real Apple `Vision` (`VNRecognizeTextRequest`, `.accurate`, `usesLanguageCorrection = true`, `automaticallyDetectsLanguage = true`, `recognitionLanguages` covering `zh-Hans`, `zh-Hant`, `en-US`, `ja-JP`, `ko-KR`) on `CGImage` / PNG `Data`, returning recognized text, `durationMilliseconds`, detected languages, and line blocks (`OCRTextBlock` with normalized bounding box & confidence).
  - Implement pure-function `OCRTextProcessor`:
    - Smart paragraph line-break merge (CJK adjacent lines joined without space, Latin/alphanumeric lines joined with space, preserving blank lines, bullet/numbered lists, markdown headings, and fenced code blocks) & clean restore to original text.
    - Excess whitespace cleanup (collapse repeated spaces/tabs while preserving intentional code indentation and paragraph breaks).
    - Selection / first-line keyword extraction and multi-engine search URL builder (Google, Bing, Baidu, GitHub, Stack Overflow, Zhihu, Wikipedia + custom URL templates with `{query}` percent-encoding).

## Testing Seam (TDD)
- `OCREngineTests`:
  - Render synthetic crisp Chinese + English `CGImage` via `CoreGraphics` / `CoreText`, run real `OCRService.recognizeLocal(imageData:)`, assert accurate text extraction, positive/fast duration, and detected language tags.
  - Test `OCRTextProcessor` line-break merging (CJK vs English vs list/heading preservation), whitespace cleanup, keyword extraction, and URL template encoding for CJK & special characters.
