import CoreGraphics
import CoreText
import Foundation
import ImageIO
import OCREngine
import ScreenMindCore
import Testing

// MARK: - Synthetic Image Helpers

private func renderCrispTextImage(
    lines: [String],
    width: Int = 1200,
    height: Int = 360,
    fontSize: CGFloat = 46
) -> CGImage {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    )!

    // Crisp white background
    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

    // High-contrast black text drawn top-to-bottom via CoreText
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.setShouldSmoothFonts(true)

    let font = CTFontCreateWithName("PingFangSC-Regular" as CFString, fontSize, nil)
    let black = CGColor(srgbRed: 0.05, green: 0.05, blue: 0.05, alpha: 1)
    let attributes: [CFString: Any] = [
        kCTFontAttributeName: font,
        kCTForegroundColorAttributeName: black
    ]

    let lineSpacing = fontSize * 1.9
    var baselineY = CGFloat(height) - fontSize * 1.8

    for text in lines {
        let attributed = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, attributes as CFDictionary)!
        let ctLine = CTLineCreateWithAttributedString(attributed)
        ctx.textPosition = CGPoint(x: 64, y: baselineY)
        CTLineDraw(ctLine, ctx)
        baselineY -= lineSpacing
    }

    return ctx.makeImage()!
}

private func encodePNG(_ image: CGImage) -> Data {
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

private struct OfflineOnlyMockOCR: OCRRecognizing {
    func recognizeLocal(imageData: Data) async throws -> OCRResult {
        OCRResult(text: "mock", durationMilliseconds: 1, detectedLanguages: ["en-US"], blocks: [])
    }

    func recognizeLocal(cgImage: CGImage) async throws -> OCRResult {
        OCRResult(text: "mock", durationMilliseconds: 1, detectedLanguages: ["en-US"], blocks: [])
    }
}

@Suite("OCREngine Offline Vision Recognition")
struct OCREngineTests {
    @Test("Default OCR languages cover Simplified/Traditional Chinese, English, Japanese, and Korean")
    func defaultLanguages() {
        let service = OCRService()
        #expect(service.preferredLanguages == ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"])
    }

    @Test("OCRRecognizing protocol stays strictly offline with only local recognition entry points")
    func protocolIsOfflineOnly() async throws {
        let mock: any OCRRecognizing = OfflineOnlyMockOCR()
        let result = try await mock.recognizeLocal(imageData: Data())
        #expect(result.text == "mock")
        #expect(result.usedAIEnhancement == false)
    }

    @Test("Recognizes crisp synthetic Chinese and English PNG via Apple Vision offline")
    func recognizesSyntheticChineseAndEnglishPNG() async throws {
        let image = renderCrispTextImage(lines: [
            "屏幕识字引擎离线测试",
            "ScreenMind Vision OCR 2026"
        ])
        let pngData = encodePNG(image)
        let service = OCRService()

        let result = try await service.recognizeLocal(imageData: pngData)

        #expect(result.text.contains("屏幕识字"))
        #expect(result.text.contains("离线测试"))
        #expect(result.text.contains("ScreenMind"))
        #expect(result.text.contains("Vision"))
        #expect(result.text.contains("2026"))
        #expect(result.durationMilliseconds > 0)
        #expect(result.durationMilliseconds < 5_000)
        #expect(result.usedAIEnhancement == false)

        #expect(result.blocks.count >= 2)
        for block in result.blocks {
            #expect(!block.text.isEmpty)
            #expect(block.confidence > 0)
            #expect(block.boundingBox.minX >= 0 && block.boundingBox.maxX <= 1.001)
            #expect(block.boundingBox.minY >= 0 && block.boundingBox.maxY <= 1.001)
            #expect(block.boundingBox.width > 0 && block.boundingBox.height > 0)
        }

        #expect(result.detectedLanguages.contains("zh-Hans"))
        #expect(result.detectedLanguages.contains("en-US"))
        #expect(result.detectedLanguageDisplayTags.contains("中"))
        #expect(result.detectedLanguageDisplayTags.contains("英"))
    }

    @Test("Recognizes text directly from CGImage and detects single-script language accurately")
    func recognizesDirectCGImageAndSingleLanguage() async throws {
        let englishImage = renderCrispTextImage(lines: [
            "Apple Vision Framework",
            "Offline Fast Recognition"
        ])
        let service = OCRService()

        let result = try await service.recognizeLocal(cgImage: englishImage)

        #expect(result.text.contains("Apple"))
        #expect(result.text.contains("Vision"))
        #expect(result.text.contains("Recognition"))
        #expect(result.detectedLanguages == ["en-US"])
        #expect(result.detectedLanguageDisplayTags == ["英"])
        #expect(result.usedAIEnhancement == false)
    }

    @Test("Returns empty result for blank image without crashing")
    func handlesBlankImageCleanly() async throws {
        let blankImage = renderCrispTextImage(lines: [])
        let service = OCRService()

        let result = try await service.recognizeLocal(cgImage: blankImage)
        #expect(result.text.isEmpty)
        #expect(result.blocks.isEmpty)
        #expect(result.detectedLanguages.isEmpty)
        #expect(result.usedAIEnhancement == false)
    }

    @Test("Throws invalidImageData when given empty or corrupt image bytes")
    func throwsOnInvalidImageData() async {
        let service = OCRService()

        await #expect(throws: ScreenMindError.invalidImageData) {
            try await service.recognizeLocal(imageData: Data())
        }

        await #expect(throws: ScreenMindError.invalidImageData) {
            try await service.recognizeLocal(imageData: Data("not-a-valid-image".utf8))
        }
    }

    @Test("Detects Simplified/Traditional Chinese, Japanese, Korean, and English language tags cleanly")
    func detectsMultiLanguageTags() {
        #expect(OCRService.detectLanguages(in: "本地离线高精度识别") == ["zh-Hans"])
        #expect(OCRService.detectLanguages(in: "繁體中文螢幕辨識測試與翻譯功能") == ["zh-Hant"])
        #expect(OCRService.detectLanguages(in: "こんにちは世界、画面テキスト認識") == ["ja-JP"])
        #expect(OCRService.detectLanguages(in: "안녕하세요 화면 텍스트 인식") == ["ko-KR"])
        #expect(OCRService.detectLanguages(in: "Swift 6 strict concurrency") == ["en-US"])
        #expect(OCRService.detectLanguages(in: "   \n\t ") == [])

        #expect(OCRResult.displayTag(for: "zh-Hans") == "中")
        #expect(OCRResult.displayTag(for: "zh-Hant") == "繁")
        #expect(OCRResult.displayTag(for: "en-US") == "英")
        #expect(OCRResult.displayTag(for: "ja-JP") == "日")
        #expect(OCRResult.displayTag(for: "ko-KR") == "韩")
    }

    @Test("OCRService.recognizeLocal respects cooperative Task cancellation and throws CancellationError")
    func respectsCooperativeTaskCancellation() async {
        let image = renderCrispTextImage(lines: [
            "Cooperative Cancellation Test",
            "ScreenMind Vision OCR"
        ])
        let service = OCRService()

        let task = Task<OCRResult, Error> {
            try await Task.sleep(nanoseconds: 50_000_000)
            return try await service.recognizeLocal(cgImage: image)
        }
        task.cancel()

        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }

        // Pre-cancelled Task executing recognizeLocal directly must also bail with CancellationError immediately
        let immediateTask = Task<OCRResult, Error> {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await service.recognizeLocal(cgImage: image)
        }
        await #expect(throws: CancellationError.self) {
            _ = try await immediateTask.value
        }
    }
}

@Suite("OCRTextProcessor Paragraph Line Break Merging")
struct OCRTextProcessorLineBreakTests {
    @Test("Joins wrapped CJK lines without inserting spaces")
    func joinsWrappedCJKLinesWithoutSpace() {
        let input = """
        在阅读论文和截图文档时，
        常会出现被强行截断的
        中文段落换行。
        """
        let expected = "在阅读论文和截图文档时，常会出现被强行截断的中文段落换行。"
        #expect(OCRTextProcessor.mergeParagraphLineBreaks(input) == expected)
    }

    @Test("Joins wrapped Latin and numeric lines with a single space")
    func joinsWrappedLatinAndNumericLinesWithSingleSpace() {
        let input = """
        Apple Vision provides fast
        offline OCR on macOS 14
        and Swift 6 concurrency.
        """
        let expected = "Apple Vision provides fast offline OCR on macOS 14 and Swift 6 concurrency."
        #expect(OCRTextProcessor.mergeParagraphLineBreaks(input) == expected)
    }

    @Test("Preserves blank lines, Markdown headings, lists, blockquotes, and fenced code blocks")
    func preservesMarkdownStructureAndCodeBlocks() {
        let input = """
        # ScreenMind 架构说明
        第一段第一行
        第一段第二行

        - 列表项一
        * 列表项二
        1. 编号步骤一
        2. 编号步骤二

        > 引用块第一行
        > 引用块第二行

        ```swift
        let a = 1
        let b = 2
        print(a + b)
        ```

        Second paragraph
        continues here.
        """

        let expected = """
        # ScreenMind 架构说明
        第一段第一行第一段第二行

        - 列表项一
        * 列表项二
        1. 编号步骤一
        2. 编号步骤二

        > 引用块第一行
        > 引用块第二行

        ```swift
        let a = 1
        let b = 2
        print(a + b)
        ```

        Second paragraph continues here.
        """

        #expect(OCRTextProcessor.mergeParagraphLineBreaks(input) == expected)
    }

    @Test("Handles mixed CJK and Latin boundaries cleanly across line breaks")
    func handlesMixedCJKAndLatinBoundaries() {
        let input = """
        本地离线引擎基于
        Apple Vision
        实现毫秒级文字识别，
        Swift 6
        严格并发安全。
        """
        let expected = "本地离线引擎基于 Apple Vision 实现毫秒级文字识别，Swift 6 严格并发安全。"
        #expect(OCRTextProcessor.mergeParagraphLineBreaks(input) == expected)
    }
}

@Suite("OCRTextProcessor Whitespace Cleanup")
struct OCRTextProcessorWhitespaceTests {
    @Test("Collapses redundant inline spaces/tabs and strips trailing whitespace")
    func collapsesInlineAndTrailingWhitespace() {
        let input = "  Apple   Vision\t\tOCR   engine   \n  中文   文本\t清理  "
        let expected = "Apple Vision OCR engine\n中文 文本 清理"
        #expect(OCRTextProcessor.cleanExtraWhitespace(input) == expected)
    }

    @Test("Preserves leading indentation inside fenced code blocks and paragraph blank lines")
    func preservesCodeIndentationAndParagraphBreaks() {
        let input = """
        First   paragraph   line.   


        ```swift
        func greet() {   
            let message = "hello    world"   
            if true {
                print(message)
            }
        }
        ```

          - nested   list   item   
        Second\t\tparagraph.   
        """

        let expected = """
        First paragraph line.

        ```swift
        func greet() {
            let message = "hello    world"
            if true {
                print(message)
            }
        }
        ```

          - nested list item
        Second paragraph.
        """

        #expect(OCRTextProcessor.cleanExtraWhitespace(input) == expected)
    }

    @Test("Returns empty string for whitespace-only input")
    func handlesWhitespaceOnlyInput() {
        #expect(OCRTextProcessor.cleanExtraWhitespace("   \t \n  \n\t ") == "")
    }
}

@Suite("OCRTextProcessor Search Keyword & URL Builder")
struct OCRTextProcessorSearchTests {
    @Test("Prefers trimmed selection over full text and normalizes internal newlines")
    func prefersSelectedText() {
        let keyword = OCRTextProcessor.extractSearchKeyword(
            selectedText: "  VNRecognizeTextRequest\n  macOS 14  ",
            fullText: "Ignored first line\nIgnored second line"
        )
        #expect(keyword == "VNRecognizeTextRequest macOS 14")
    }

    @Test("Falls back to first meaningful line when selection is empty and caps length cleanly")
    func fallsBackToFirstMeaningfulLineAndCapsLength() {
        let fallback = OCRTextProcessor.extractSearchKeyword(
            selectedText: "   \n\t ",
            fullText: "\n\n```swift\n## Swift 6 Concurrency Error\nSecond line"
        )
        #expect(fallback == "Swift 6 Concurrency Error")

        let longLine = String(repeating: "a", count: 180)
        let capped = OCRTextProcessor.extractSearchKeyword(selectedText: nil, fullText: longLine)
        #expect(capped.count == 120)
        #expect(capped == String(repeating: "a", count: 120))

        #expect(OCRTextProcessor.extractSearchKeyword(selectedText: nil, fullText: "  \n\t  ") == "")
    }

    @Test("Covers all 7 built-in search engines and builds valid encoded URLs")
    func builtInSearchEngines() {
        #expect(BuiltInSearchEngine.allCases.count == 7)
        let expectedEngines: [BuiltInSearchEngine] = [
            .google, .bing, .baidu, .github, .stackOverflow, .zhihu, .wikipedia
        ]
        for engine in expectedEngines {
            let url = OCRTextProcessor.buildSearchURL(query: "Swift OCR", engine: engine)
            #expect(url != nil)
            #expect(url?.scheme == "https")
            #expect(url?.absoluteString.contains("Swift%20OCR") == true)
        }
    }

    @Test("Percent-encodes CJK and query-reserved characters safely in custom and built-in templates")
    func percentEncodesCJKAndReservedCharacters() {
        let query = "C++ & Swift=6 中文 #错误?100%"
        let url = OCRTextProcessor.buildSearchURL(
            query: query,
            template: "https://search.example.com/query?lang=zh&q={query}"
        )
        #expect(url != nil)
        let raw = url?.absoluteString ?? ""
        #expect(raw.contains("%2B%2B"))
        #expect(raw.contains("%26"))
        #expect(raw.contains("%3D"))
        #expect(raw.contains("%23"))
        #expect(raw.contains("%3F"))
        #expect(raw.contains("%25"))
        #expect(raw.contains("%E4%B8%AD%E6%96%87"))

        let components = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        let decodedQ = components?.queryItems?.first(where: { $0.name == "q" })?.value
        #expect(decodedQ == query)
    }

    @Test("Rejects empty queries and invalid search templates")
    func rejectsEmptyQueriesAndInvalidTemplates() {
        #expect(OCRTextProcessor.buildSearchURL(query: "   \n ", engine: .google) == nil)
        #expect(OCRTextProcessor.buildSearchURL(query: "Swift", template: "https://example.com/search") == nil)
        #expect(OCRTextProcessor.buildSearchURL(query: "Swift", template: "not a url {query}") == nil)

        let custom = CustomSearchEngineTemplate(
            name: "Swift Docs",
            urlTemplate: "https://docs.swift.org/search?q={query}"
        )
        let customURL = OCRTextProcessor.buildSearchURL(query: "TaskGroup 并发", customEngine: custom)
        #expect(customURL?.absoluteString == "https://docs.swift.org/search?q=TaskGroup%20%E5%B9%B6%E5%8F%91")
    }
}
