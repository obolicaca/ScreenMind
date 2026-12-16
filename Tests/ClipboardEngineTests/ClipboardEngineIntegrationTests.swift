import ClipboardEngine
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import OCREngine
import ScreenMindCore
import ScreenMindStorage
import Testing
import UniformTypeIdentifiers

private final class SpyPasteboardWriter: PasteboardWriting, @unchecked Sendable {
    private let lock = NSLock()
    private var nextCount = 100
    var lastText: String?
    var lastImageData: Data?
    var lastFilePaths: [String] = []
    var lastIncludedInternalMarker: Bool = false

    func writeText(_ text: String, includeInternalMarker: Bool) async -> Int {
        lock.withLock {
            nextCount += 1
            lastText = text
            lastImageData = nil
            lastIncludedInternalMarker = includeInternalMarker
            return nextCount
        }
    }

    func writeImage(pngData: Data, fallbackText: String?, includeInternalMarker: Bool) async -> Int {
        lock.withLock {
            nextCount += 1
            lastImageData = pngData
            lastText = fallbackText
            lastIncludedInternalMarker = includeInternalMarker
            return nextCount
        }
    }

    func writeFilePaths(_ paths: [String], plainTextOnly: Bool, includeInternalMarker: Bool) async -> Int {
        lock.withLock {
            nextCount += 1
            lastFilePaths = paths
            lastText = paths.joined(separator: "\n")
            lastImageData = nil
            lastIncludedInternalMarker = includeInternalMarker
            return nextCount
        }
    }
}

private final class SpyPasteKeyDispatcher: PasteKeyDispatching, @unchecked Sendable {
    private let lock = NSLock()
    private var trusted: Bool
    private(set) var dispatchCount = 0

    init(trusted: Bool) {
        self.trusted = trusted
    }

    func isAccessibilityTrusted() -> Bool {
        lock.withLock { trusted }
    }

    func dispatchCommandV() async {
        lock.withLock { dispatchCount += 1 }
    }
}

private func makeSyntheticTextPNG(lines: [String], width: Int = 920, height: Int = 240) -> Data {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

    let font = CTFontCreateWithName("PingFangSC-Regular" as CFString, 42, nil)
    let black = CGColor(red: 0, green: 0, blue: 0, alpha: 1)

    for (index, text) in lines.enumerated() {
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: black
        ]
        let attrStr = CFAttributedStringCreate(nil, text as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)
        let baselineY = CGFloat(height - 76 - index * 70)
        ctx.textPosition = CGPoint(x: 36, y: baselineY)
        CTLineDraw(line, ctx)
    }

    let image = ctx.makeImage()!
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
    return data as Data
}

@Suite("ClipboardEngine Background OCR, AutoPaste, Retention & Layout")
struct ClipboardEngineIntegrationTests {
    private func makeTempStore() throws -> (SQLiteStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("screenmind-clip-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (SQLiteStore(databaseURL: dir.appendingPathComponent("screenmind.sqlite")), dir)
    }

    @Test("End-to-end image ingest generates thumbnail, runs real offline Vision OCR serially, and makes screenshot text searchable via FTS5")
    func endToEndImageBackgroundOCRAndSearch() async throws {
        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await store.initializeSchema()

        let writer = SpyPasteboardWriter()
        let service = ClipboardService(
            storage: store,
            ocr: OCRService(),
            writer: writer,
            keyDispatcher: SpyPasteKeyDispatcher(trusted: false),
            configurationProvider: {
                ClipboardServiceConfiguration(
                    ignoredBundleIDs: AppSettings().ignoredBundleIDs,
                    backgroundImageOCR: true,
                    retentionDays: 30,
                    maxItems: 1000
                )
            }
        )

        let png = makeSyntheticTextPNG(lines: ["ScreenMind 超级剪贴板", "SQLite FTS5 Search 2026"])
        await service.ingestCapturedImage(
            pngData: png,
            pixelSize: CGSize(width: 920, height: 240),
            sourceAppName: "ScreenMind"
        )
        await service.waitForBackgroundOCRIdle()

        // Must be searchable by BOTH English and Chinese keywords inside the screenshot via FTS5
        let hits = try await service.search(query: "ScreenMind", filter: .image)
        #expect(hits.count == 1)
        let chineseHits = try await service.search(query: "超级剪贴板", filter: .image)
        #expect(chineseHits.count == 1)
        let item = try #require(hits.first)
        #expect(item.mediaRelativePath != nil)
        #expect(item.thumbRelativePath != nil)
        #expect(item.ocrText?.contains("ScreenMind") == true)

        // Manual retention cleanup runs cleanly without removing fresh items
        let report = try await service.runRetentionCleanupNow()
        #expect(report.prunedRecords == 0)
        #expect(report.sweptOrphanFiles == 0)

        // Copying the same image again must deduplicate (copyCount == 2) without leaking orphan files
        await service.ingestCapturedImage(
            pngData: png,
            pixelSize: CGSize(width: 920, height: 240),
            sourceAppName: "ScreenMind"
        )
        let afterDup = try await service.recentItems(limit: 10)
        #expect(afterDup.count == 1)
        #expect(afterDup.first?.copyCount == 2)

        // Single-click copy writes with internal marker and bumps copyCount to 3
        let copied = try await service.copyItem(itemID: item.id, plainTextOnly: false)
        #expect(copied?.copyCount == 3)
        #expect(writer.lastIncludedInternalMarker == true)
        #expect(writer.lastImageData != nil)
    }

    @Test("AutoPastePerformer dispatches Cmd+V when trusted and degrades gracefully when Accessibility is denied")
    func autoPastePerformerPermissionAndFallback() async {
        let record = ClipboardRecord(
            contentType: "rtf",
            contentHash: "hash-rtf-1",
            textContent: "纯文本内容验证",
            sourceAppName: "Notes",
            metaSummary: "7 字符"
        )

        // Case 1: Accessibility trusted -> writes pasteboard with internal marker & dispatches Cmd+V
        let writerTrusted = SpyPasteboardWriter()
        let dispatcherTrusted = SpyPasteKeyDispatcher(trusted: true)
        let trustedPerformer = AutoPastePerformer(writer: writerTrusted, keyDispatcher: dispatcherTrusted)
        let trustedOutcome = await trustedPerformer.performPaste(
            for: record,
            mediaData: nil,
            plainTextOnly: true,
            beforeKeyPress: nil
        )
        #expect(trustedOutcome.result == .pasted)
        #expect(dispatcherTrusted.dispatchCount == 1)
        #expect(writerTrusted.lastText == "纯文本内容验证")
        #expect(writerTrusted.lastIncludedInternalMarker == true)

        // Case 2: Accessibility NOT trusted -> copies cleanly, sends zero key events, returns fallback result
        let writerDenied = SpyPasteboardWriter()
        let dispatcherDenied = SpyPasteKeyDispatcher(trusted: false)
        let deniedPerformer = AutoPastePerformer(writer: writerDenied, keyDispatcher: dispatcherDenied)
        let deniedOutcome = await deniedPerformer.performPaste(
            for: record,
            mediaData: nil,
            plainTextOnly: true,
            beforeKeyPress: nil
        )
        #expect(deniedOutcome.result == .copiedFallbackRequiresAccessibility)
        #expect(dispatcherDenied.dispatchCount == 0)
        #expect(writerDenied.lastText == "纯文本内容验证")
    }

    @Test("SuperClipboardLayoutMath keeps 480pt left anchor zero-jitter and clamps cleanly at screen right edge")
    func layoutMathExpandCollapseAndClamp() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

        // Expanding in the middle of the screen preserves origin.x exactly (zero left-pane jump)
        let midCollapsed = CGRect(x: 200, y: 150, width: 480, height: 600)
        let midExpanded = SuperClipboardLayoutMath.frameForToggle(
            currentFrame: midCollapsed,
            expand: true,
            visibleScreenFrame: screen
        )
        #expect(midExpanded.origin.x == 200)
        #expect(midExpanded.width == 960)
        #expect(midExpanded.height == 600)

        // Expanding near the right edge clamps inside visibleScreenFrame with safety margin
        let rightCollapsed = CGRect(x: 920, y: 150, width: 480, height: 600)
        let rightExpanded = SuperClipboardLayoutMath.frameForToggle(
            currentFrame: rightCollapsed,
            expand: true,
            visibleScreenFrame: screen
        )
        #expect(rightExpanded.width == 960)
        #expect(rightExpanded.maxX <= screen.maxX - SuperClipboardLayoutMath.edgeMargin)
        #expect(rightExpanded.minX >= screen.minX + SuperClipboardLayoutMath.edgeMargin)

        // Collapsing preserves origin.x and returns to 480pt
        let collapsedBack = SuperClipboardLayoutMath.frameForToggle(
            currentFrame: midExpanded,
            expand: false,
            visibleScreenFrame: screen
        )
        #expect(collapsedBack.origin.x == 200)
        #expect(collapsedBack.width == 480)
    }

    @Test("Exported recording file ingest persists searchable file record and marks anti-loop copy cleanly")
    func exportedRecordingFileIngestAndAntiLoopCopy() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScreenMindClipExportIngestTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = SQLiteStore(databaseURL: tempDir.appendingPathComponent("clipboard.sqlite"))
        try await store.initializeSchema()
        let writer = SpyPasteboardWriter()
        let service = ClipboardService(
            storage: store,
            ocr: OCRService(),
            writer: writer,
            keyDispatcher: SpyPasteKeyDispatcher(trusted: false)
        )

        let exportedGIF = tempDir.appendingPathComponent("ScreenMind-Rec-Demo.gif")
        try Data(repeating: 0x42, count: 4096).write(to: exportedGIF)

        await service.ingestExportedFile(url: exportedGIF, sourceAppName: "ScreenMind")
        let hits = try await service.search(query: "ScreenMind-Rec-Demo", filter: .all)
        #expect(hits.count == 1)
        let record = try #require(hits.first)
        #expect(record.contentKind == .file)
        #expect(record.textContent == exportedGIF.path)
        #expect(record.metaSummary.contains("GIF"))

        await service.copyFileMarkedInternal(url: exportedGIF)
        #expect(writer.lastIncludedInternalMarker == true)
        #expect(writer.lastFilePaths == [exportedGIF.path])
    }

    @Test("ClipboardAIContextBuilder merges multiple selected clips into numbered context and picks primary image attachment")
    func aiContextBuilderMergesMultiSelectRecords() {
        let textItem = ClipboardRecord(
            contentType: "code",
            contentHash: "h1",
            textContent: "fatal error: unexpectedly found nil",
            sourceAppName: "Terminal",
            metaSummary: "1 行代码"
        )
        let imgItem = ClipboardRecord(
            contentType: "image",
            contentHash: "h2",
            ocrText: "HTTP 502 Bad Gateway",
            mediaRelativePath: "media/clipboard/sample.png",
            sourceAppName: "Chrome",
            metaSummary: "PNG 1024×768"
        )

        let merged = ClipboardAIContextBuilder.build(from: [textItem, imgItem])
        #expect(merged.itemCount == 2)
        #expect(merged.primaryImageRecord?.id == imgItem.id)
        #expect(merged.combinedText.contains("[1]"))
        #expect(merged.combinedText.contains("Terminal"))
        #expect(merged.combinedText.contains("fatal error: unexpectedly found nil"))
        #expect(merged.combinedText.contains("[2]"))
        #expect(merged.combinedText.contains("Chrome"))
        #expect(merged.combinedText.contains("HTTP 502 Bad Gateway"))
    }

    @Test("BackgroundImageOCRQueue generation guard prevents cancelled in-flight OCR from clobbering new jobs")
    func backgroundOCRQueueCancelGenerationSafety() async throws {
        actor GatedSlowFakeOCR: OCRRecognizing {
            private var callIndex = 0
            private var firstStarted = false
            private var startedWaiter: CheckedContinuation<Void, Never>?
            private var releaseWaiter: CheckedContinuation<Void, Never>?

            func waitUntilFirstStarted() async {
                if firstStarted { return }
                await withCheckedContinuation { startedWaiter = $0 }
            }

            func releaseFirst() {
                releaseWaiter?.resume()
                releaseWaiter = nil
            }

            func recognizeLocal(imageData: Data) async throws -> OCRResult {
                callIndex += 1
                let current = callIndex
                if current == 1 {
                    firstStarted = true
                    startedWaiter?.resume()
                    startedWaiter = nil
                    // Pause deterministically in-flight, ignoring Task cancellation just like an uninterruptible Vision call.
                    await withCheckedContinuation { releaseWaiter = $0 }
                    return OCRResult(text: "STALE_CANCELLED_TEXT", durationMilliseconds: 80)
                }
                return OCRResult(text: "FRESH_ACTIVE_TEXT", durationMilliseconds: 5)
            }

            func recognizeLocal(cgImage: CGImage) async throws -> OCRResult {
                OCRResult(text: "", durationMilliseconds: 0)
            }
        }

        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await store.initializeSchema()

        let staleRec = ClipboardRecord(contentType: "image", contentHash: "h-stale", sourceAppName: "Test")
        let freshRec = ClipboardRecord(contentType: "image", contentHash: "h-fresh", sourceAppName: "Test")
        try await store.upsertClipboard(staleRec)
        try await store.upsertClipboard(freshRec)

        let fakeOCR = GatedSlowFakeOCR()
        let queue = BackgroundImageOCRQueue(
            ocr: fakeOCR,
            storage: store,
            onOCRCompleted: { _, _ in }
        )

        await queue.enqueue(itemID: staleRec.id, pngData: Data([1, 2, 3]))
        await fakeOCR.waitUntilFirstStarted()
        await queue.cancelAll()
        await queue.enqueue(itemID: freshRec.id, pngData: Data([4, 5, 6]))
        await queue.waitUntilIdle()
        await fakeOCR.releaseFirst()
        // Give the released stale task a brief tick to verify its return value is dropped
        try? await Task.sleep(nanoseconds: 25_000_000)

        let fetchedStale = try await store.fetchClipboardItem(id: staleRec.id)
        let fetchedFresh = try await store.fetchClipboardItem(id: freshRec.id)
        #expect(fetchedStale?.ocrText == nil)
        #expect(fetchedFresh?.ocrText == "FRESH_ACTIVE_TEXT")
    }

    @Test("BackgroundImageOCRQueue.cancel(itemIDs:) drops both in-flight and queued deleted items without disrupting surviving jobs")
    func backgroundOCRQueueSelectiveCancelByItemIDs() async throws {
        actor GatedTaggedOCR: OCRRecognizing {
            private let gatedTag: String
            private var gatedStarted = false
            private var startedWaiter: CheckedContinuation<Void, Never>?
            private var releaseWaiter: CheckedContinuation<Void, Never>?

            init(gatedTag: String) {
                self.gatedTag = gatedTag
            }

            func waitUntilGatedStarted() async {
                if gatedStarted { return }
                await withCheckedContinuation { startedWaiter = $0 }
            }

            func releaseGated() {
                releaseWaiter?.resume()
                releaseWaiter = nil
            }

            func recognizeLocal(imageData: Data) async throws -> OCRResult {
                let tag = String(decoding: imageData, as: UTF8.self)
                if tag == gatedTag {
                    gatedStarted = true
                    startedWaiter?.resume()
                    startedWaiter = nil
                    await withCheckedContinuation { releaseWaiter = $0 }
                }
                return OCRResult(text: "OCR_\(tag)", durationMilliseconds: 10)
            }

            func recognizeLocal(cgImage: CGImage) async throws -> OCRResult {
                OCRResult(text: "", durationMilliseconds: 0)
            }
        }

        actor CallbackCollector {
            private(set) var completedIDs: [UUID] = []
            func append(_ id: UUID) { completedIDs.append(id) }
        }

        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await store.initializeSchema()

        let rec1 = ClipboardRecord(contentType: "image", contentHash: "h-sel-1", sourceAppName: "Test")
        let rec2 = ClipboardRecord(contentType: "image", contentHash: "h-sel-2", sourceAppName: "Test")
        let rec3 = ClipboardRecord(contentType: "image", contentHash: "h-sel-3", sourceAppName: "Test")
        for rec in [rec1, rec2, rec3] {
            try await store.upsertClipboard(rec)
        }

        let collector = CallbackCollector()
        let ocr = GatedTaggedOCR(gatedTag: "ITEM_1")
        let queue = BackgroundImageOCRQueue(
            ocr: ocr,
            storage: store,
            onOCRCompleted: { id, _ in
                await collector.append(id)
            }
        )

        await queue.enqueue(itemID: rec1.id, pngData: Data("ITEM_1".utf8))
        await queue.enqueue(itemID: rec2.id, pngData: Data("ITEM_2".utf8))
        await queue.enqueue(itemID: rec3.id, pngData: Data("ITEM_3".utf8))
        // Deterministically wait until ITEM_1 is in-flight, cancel ITEM_1 & queued ITEM_2, then release ITEM_1
        await ocr.waitUntilGatedStarted()
        await queue.cancel(itemIDs: [rec1.id, rec2.id])
        await ocr.releaseGated()
        await queue.waitUntilIdle()

        #expect(try await store.fetchClipboardItem(id: rec1.id)?.ocrText == nil)
        #expect(try await store.fetchClipboardItem(id: rec2.id)?.ocrText == nil)
        #expect(try await store.fetchClipboardItem(id: rec3.id)?.ocrText == "OCR_ITEM_3")
        #expect(await collector.completedIDs == [rec3.id])
    }

    @Test("BackgroundImageOCRQueue.cancelAll(except:) preserves pinned jobs while cancelling all unpinned active and queued jobs")
    func backgroundOCRQueueCancelAllExceptPinned() async throws {
        actor GatedTaggedOCR: OCRRecognizing {
            private let gatedTag: String
            private var gatedStarted = false
            private var startedWaiter: CheckedContinuation<Void, Never>?
            private var releaseWaiter: CheckedContinuation<Void, Never>?

            init(gatedTag: String) {
                self.gatedTag = gatedTag
            }

            func waitUntilGatedStarted() async {
                if gatedStarted { return }
                await withCheckedContinuation { startedWaiter = $0 }
            }

            func releaseGated() {
                releaseWaiter?.resume()
                releaseWaiter = nil
            }

            func recognizeLocal(imageData: Data) async throws -> OCRResult {
                let tag = String(decoding: imageData, as: UTF8.self)
                if tag == gatedTag {
                    gatedStarted = true
                    startedWaiter?.resume()
                    startedWaiter = nil
                    await withCheckedContinuation { releaseWaiter = $0 }
                }
                return OCRResult(text: "OCR_\(tag)", durationMilliseconds: 10)
            }

            func recognizeLocal(cgImage: CGImage) async throws -> OCRResult {
                OCRResult(text: "", durationMilliseconds: 0)
            }
        }

        let (store, dir) = try makeTempStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try await store.initializeSchema()

        let unpinned1 = ClipboardRecord(contentType: "image", contentHash: "u1", sourceAppName: "Test", isPinned: false)
        let unpinned2 = ClipboardRecord(contentType: "image", contentHash: "u2", sourceAppName: "Test", isPinned: false)
        let pinned = ClipboardRecord(contentType: "image", contentHash: "p1", sourceAppName: "Test", isPinned: true)
        for rec in [unpinned1, unpinned2, pinned] {
            try await store.upsertClipboard(rec)
        }

        let ocr = GatedTaggedOCR(gatedTag: "UNPIN_1")
        let queue = BackgroundImageOCRQueue(
            ocr: ocr,
            storage: store,
            onOCRCompleted: { _, _ in }
        )

        await queue.enqueue(itemID: unpinned1.id, pngData: Data("UNPIN_1".utf8))
        await queue.enqueue(itemID: unpinned2.id, pngData: Data("UNPIN_2".utf8))
        await queue.enqueue(itemID: pinned.id, pngData: Data("PIN_1".utf8))
        await ocr.waitUntilGatedStarted()

        await queue.cancelAll(except: [pinned.id])
        await ocr.releaseGated()
        await queue.waitUntilIdle()

        #expect(try await store.fetchClipboardItem(id: unpinned1.id)?.ocrText == nil)
        #expect(try await store.fetchClipboardItem(id: unpinned2.id)?.ocrText == nil)
        #expect(try await store.fetchClipboardItem(id: pinned.id)?.ocrText == "OCR_PIN_1")
    }
}
