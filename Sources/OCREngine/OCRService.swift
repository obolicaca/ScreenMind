import CoreGraphics
import Foundation
import ImageIO
import NaturalLanguage
import ScreenMindCore
import Vision

/// A single recognized text line/block with its normalized Vision bounding box (`0...1`, bottom-left origin)
/// and recognition confidence (`0...1`).
public struct OCRTextBlock: Equatable, Sendable {
    public let text: String
    public let boundingBox: CGRect
    public let confidence: Float

    public init(text: String, boundingBox: CGRect, confidence: Float) {
        self.text = text
        self.boundingBox = boundingBox
        self.confidence = confidence
    }
}

/// Result of an offline Apple Vision OCR pass (or an external VLM enhancement assembled by `AppCoordinator`).
public struct OCRResult: Equatable, Sendable {
    public let text: String
    public let durationMilliseconds: Int
    public let detectedLanguages: [String]
    public let blocks: [OCRTextBlock]
    public let usedAIEnhancement: Bool

    public init(
        text: String,
        durationMilliseconds: Int = 0,
        detectedLanguages: [String] = [],
        blocks: [OCRTextBlock] = [],
        usedAIEnhancement: Bool = false
    ) {
        self.text = text
        self.durationMilliseconds = durationMilliseconds
        self.detectedLanguages = detectedLanguages
        self.blocks = blocks
        self.usedAIEnhancement = usedAIEnhancement
    }

    /// Concise status-bar labels mapped from `detectedLanguages` (e.g. `["zh-Hans", "en-US"]` -> `["中", "英"]`).
    public var detectedLanguageDisplayTags: [String] {
        detectedLanguages.map(Self.displayTag(for:))
    }

    public static func displayTag(for languageCode: String) -> String {
        let lower = languageCode.lowercased()
        if lower == "zh-hant" || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-hk") {
            return "繁"
        }
        if lower.hasPrefix("zh") {
            return "中"
        }
        if lower.hasPrefix("en") {
            return "英"
        }
        if lower.hasPrefix("ja") {
            return "日"
        }
        if lower.hasPrefix("ko") {
            return "韩"
        }
        return languageCode
    }
}

/// Strictly offline OCR engine protocol (ADR-0003).
/// VLM visual enhancement lives in `AIEngine` and is orchestrated by `AppCoordinator`.
public protocol OCRRecognizing: Sendable {
    func recognizeLocal(imageData: Data) async throws -> OCRResult
    func recognizeLocal(cgImage: CGImage) async throws -> OCRResult
}

/// Apple Vision offline OCR engine (`VNRecognizeTextRequest`, `.accurate`, automatic language detection).
public final class OCRService: OCRRecognizing, Sendable {
    public static let defaultLanguages: [String] = [
        "zh-Hans",
        "zh-Hant",
        "en-US",
        "ja-JP",
        "ko-KR"
    ]

    public let preferredLanguages: [String]
    private let recognitionQueue: DispatchQueue

    public init(preferredLanguages: [String] = OCRService.defaultLanguages) {
        self.preferredLanguages = preferredLanguages
        self.recognitionQueue = DispatchQueue(
            label: "com.screenmind.ocrengine.vision",
            qos: .userInitiated,
            attributes: .concurrent
        )
    }

    public func recognizeLocal(imageData: Data) async throws -> OCRResult {
        try Task.checkCancellation()
        guard !imageData.isEmpty,
              let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ScreenMindError.invalidImageData
        }

        let orientation = Self.imageOrientation(from: source)
        return try await recognizeLocal(cgImage: cgImage, orientation: orientation)
    }

    public func recognizeLocal(cgImage: CGImage) async throws -> OCRResult {
        try await recognizeLocal(cgImage: cgImage, orientation: .up)
    }

    // MARK: - Private Vision Pipeline

    private final class VisionCancelBox: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        private var request: VNRecognizeTextRequest?

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        func attach(_ req: VNRecognizeTextRequest) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if cancelled { return false }
            request = req
            return true
        }

        func cancel() {
            lock.lock()
            cancelled = true
            let active = request
            request = nil
            lock.unlock()
            active?.cancel()
        }
    }

    private func recognizeLocal(
        cgImage: CGImage,
        orientation: CGImagePropertyOrientation
    ) async throws -> OCRResult {
        try Task.checkCancellation()
        let languages = preferredLanguages
        let cancelBox = VisionCancelBox()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                recognitionQueue.async {
                    if cancelBox.isCancelled {
                        continuation.resume(throwing: CancellationError())
                        return
                    }

                    let start = ContinuousClock.now

                    let request = VNRecognizeTextRequest()
                    request.recognitionLevel = .accurate
                    request.usesLanguageCorrection = true
                    request.automaticallyDetectsLanguage = true
                    request.recognitionLanguages = languages

                    guard cancelBox.attach(request) else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }

                    let handler = VNImageRequestHandler(
                        cgImage: cgImage,
                        orientation: orientation,
                        options: [:]
                    )

                    do {
                        try handler.perform([request])
                        if cancelBox.isCancelled {
                            continuation.resume(throwing: CancellationError())
                            return
                        }
                        let observations = request.results ?? []

                        var blocks: [OCRTextBlock] = []
                        blocks.reserveCapacity(observations.count)

                        for observation in observations {
                            guard let candidate = observation.topCandidates(1).first else { continue }
                            let line = candidate.string
                            guard !line.isEmpty else { continue }
                            blocks.append(
                                OCRTextBlock(
                                    text: line,
                                    boundingBox: observation.boundingBox,
                                    confidence: candidate.confidence
                                )
                            )
                        }

                        let text = blocks.map(\.text).joined(separator: "\n")
                        let detectedLanguages = Self.detectLanguages(in: text)
                        let elapsed = start.duration(to: .now)
                        let durationMilliseconds = Self.milliseconds(from: elapsed)

                        AppLogger.ocr.debug(
                            "Vision OCR finished: \(blocks.count, privacy: .public) blocks in \(durationMilliseconds, privacy: .public)ms"
                        )

                        continuation.resume(
                            returning: OCRResult(
                                text: text,
                                durationMilliseconds: durationMilliseconds,
                                detectedLanguages: detectedLanguages,
                                blocks: blocks,
                                usedAIEnhancement: false
                            )
                        )
                    } catch {
                        if cancelBox.isCancelled {
                            continuation.resume(throwing: CancellationError())
                            return
                        }
                        AppLogger.ocr.error(
                            "Vision OCR failed: \(error.localizedDescription, privacy: .public)"
                        )
                        continuation.resume(
                            throwing: ScreenMindError.ocrFailed(error.localizedDescription)
                        )
                    }
                }
            }
        } onCancel: {
            cancelBox.cancel()
        }
    }

    private static func imageOrientation(from source: CGImageSource) -> CGImagePropertyOrientation {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let rawOrientation = properties[kCGImagePropertyOrientation] as? UInt32,
              let orientation = CGImagePropertyOrientation(rawValue: rawOrientation) else {
            return .up
        }
        return orientation
    }

    private static func milliseconds(from duration: Duration) -> Int {
        let components = duration.components
        let ms = Double(components.seconds) * 1_000.0 + Double(components.attoseconds) / 1e15
        if ms <= 0 {
            return 0
        }
        return max(1, Int(ms.rounded()))
    }

    // MARK: - Language Detection

    /// Detects scripts/languages present in recognized OCR text using Unicode script analysis
    /// combined with `NLLanguageRecognizer` for Simplified/Traditional Chinese and non-CJK fallback.
    public static func detectLanguages(in text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var hanCount = 0
        var kanaCount = 0
        var hangulCount = 0
        var latinCount = 0
        var hanCharacters = ""

        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v) ||
                (0x3400...0x4DBF).contains(v) ||
                (0xF900...0xFAFF).contains(v) ||
                (0x20000...0x2CEAF).contains(v) {
                hanCount += 1
                hanCharacters.unicodeScalars.append(scalar)
            } else if (0x3040...0x309F).contains(v) ||
                (0x30A0...0x30FF).contains(v) ||
                (0x31F0...0x31FF).contains(v) {
                kanaCount += 1
            } else if (0xAC00...0xD7AF).contains(v) ||
                (0x1100...0x11FF).contains(v) ||
                (0x3130...0x318F).contains(v) {
                hangulCount += 1
            } else if (0x0041...0x005A).contains(v) ||
                (0x0061...0x007A).contains(v) ||
                (0x00C0...0x024F).contains(v) {
                latinCount += 1
            }
        }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 5)

        var detected: [(code: String, weight: Int, order: Int)] = []

        if kanaCount > 0 {
            detected.append(("ja-JP", kanaCount + hanCount, 3))
        }

        if hangulCount > 0 {
            detected.append(("ko-KR", hangulCount, 4))
        }

        if hanCount > 0 {
            let chineseWeight = (hypotheses[.simplifiedChinese] ?? 0) + (hypotheses[.traditionalChinese] ?? 0)
            let isLikelyPureJapanese = kanaCount > 0 && chineseWeight < 0.25
            if !isLikelyPureJapanese {
                let chineseCode = resolveChineseVariant(from: hanCharacters, overallHypotheses: hypotheses)
                detected.append((chineseCode, hanCount, chineseCode == "zh-Hans" ? 0 : 1))
            }
        }

        if latinCount > 0 {
            detected.append(("en-US", latinCount, 2))
        }

        if detected.isEmpty,
           let dominant = recognizer.dominantLanguage,
           dominant != .undetermined {
            return [dominant.rawValue]
        }

        return detected
            .sorted { lhs, rhs in
                if lhs.weight != rhs.weight {
                    return lhs.weight > rhs.weight
                }
                return lhs.order < rhs.order
            }
            .map(\.code)
    }

    private static func resolveChineseVariant(
        from hanCharacters: String,
        overallHypotheses: [NLLanguage: Double]
    ) -> String {
        let hanRecognizer = NLLanguageRecognizer()
        hanRecognizer.languageConstraints = [.simplifiedChinese, .traditionalChinese]
        hanRecognizer.processString(hanCharacters)
        let hanHypotheses = hanRecognizer.languageHypotheses(withMaximum: 2)

        let hantScore = hanHypotheses[.traditionalChinese] ?? overallHypotheses[.traditionalChinese] ?? 0
        let hansScore = hanHypotheses[.simplifiedChinese] ?? overallHypotheses[.simplifiedChinese] ?? 0
        if hantScore > hansScore && hantScore >= 0.55 {
            return "zh-Hant"
        }
        return "zh-Hans"
    }
}
