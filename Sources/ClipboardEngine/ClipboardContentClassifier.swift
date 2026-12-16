import AppKit
import CoreGraphics
import CryptoKit
import Foundation

public struct PasteboardSnapshot: Equatable, Sendable {
    public let changeCount: Int
    public let types: [String]
    public let sourceAppBundleID: String?
    public let sourceAppName: String
    public let plainText: String?
    public let rtfData: Data?
    public let imageData: Data?
    public let fileURLs: [URL]

    public init(
        changeCount: Int,
        types: [String],
        sourceAppBundleID: String? = nil,
        sourceAppName: String,
        plainText: String? = nil,
        rtfData: Data? = nil,
        imageData: Data? = nil,
        fileURLs: [URL] = []
    ) {
        self.changeCount = changeCount
        self.types = types
        self.sourceAppBundleID = sourceAppBundleID
        self.sourceAppName = sourceAppName
        self.plainText = plainText
        self.rtfData = rtfData
        self.imageData = imageData
        self.fileURLs = fileURLs
    }
}

public struct ClassifiedClipboardPayload: Equatable, Sendable {
    public let contentType: ClipboardContentType
    public let contentHash: String
    public let textContent: String?
    public let pngData: Data?
    public let thumbJPEGData: Data?
    public let pixelSize: CGSize?
    public let metaSummary: String

    public init(
        contentType: ClipboardContentType,
        contentHash: String,
        textContent: String? = nil,
        pngData: Data? = nil,
        thumbJPEGData: Data? = nil,
        pixelSize: CGSize? = nil,
        metaSummary: String
    ) {
        self.contentType = contentType
        self.contentHash = contentHash
        self.textContent = textContent
        self.pngData = pngData
        self.thumbJPEGData = thumbJPEGData
        self.pixelSize = pixelSize
        self.metaSummary = metaSummary
    }
}

/// Pure classifier & SHA-256 deduplication key builder for pasteboard snapshots (`FR-02.1` & `FR-02.2`).
public enum ClipboardContentClassifier {
    public static func classify(_ snapshot: PasteboardSnapshot) -> ClassifiedClipboardPayload? {
        let hasFileURLs = !snapshot.fileURLs.isEmpty
        let hasExplicitPNG = snapshot.types.contains("public.png")

        // Finder file copies attach both `public.file-url` and a `public.tiff` file icon;
        // prefer `.file` unless an explicit PNG image was placed on the pasteboard.
        if hasFileURLs && !hasExplicitPNG {
            let paths = snapshot.fileURLs.map(\.path)
            let joined = paths.joined(separator: "\n")
            let summary: String
            if paths.count == 1, let firstName = snapshot.fileURLs.first?.lastPathComponent {
                summary = "文件 · \(firstName)"
            } else {
                summary = "\(paths.count) 个文件"
            }
            return ClassifiedClipboardPayload(
                contentType: .file,
                contentHash: sha256Hex(Data(("file:" + joined).utf8)),
                textContent: joined,
                metaSummary: summary
            )
        }

        if let rawImage = snapshot.imageData,
           let normalized = ClipboardImageProcessor.normalizeImageData(rawImage) {
            let w = Int(normalized.pixelSize.width)
            let h = Int(normalized.pixelSize.height)
            return ClassifiedClipboardPayload(
                contentType: .image,
                contentHash: sha256Hex(normalized.pngData),
                textContent: nil,
                pngData: normalized.pngData,
                thumbJPEGData: normalized.thumbJPEGData,
                pixelSize: normalized.pixelSize,
                metaSummary: "PNG \(w)×\(h)"
            )
        }

        let resolvedText: String? = {
            if let plain = snapshot.plainText, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return plain
            }
            if let rtfData = snapshot.rtfData,
               let attr = NSAttributedString(rtf: rtfData, documentAttributes: nil),
               !attr.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return attr.string
            }
            return nil
        }()

        guard let text = resolvedText else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let hash = sha256Hex(Data(text.utf8))

        if let host = detectSingleLineURLHost(trimmed) {
            return ClassifiedClipboardPayload(
                contentType: .link,
                contentHash: hash,
                textContent: trimmed,
                metaSummary: host.isEmpty ? "网页链接" : "链接 · \(host)"
            )
        }

        if looksLikeCode(trimmed) {
            let lineCount = trimmed.split(separator: "\n", omittingEmptySubsequences: false).count
            let summary = lineCount > 1 ? "\(lineCount) 行代码" : "\(trimmed.count) 字符代码"
            return ClassifiedClipboardPayload(
                contentType: .code,
                contentHash: hash,
                textContent: text,
                metaSummary: summary
            )
        }

        if snapshot.rtfData != nil {
            return ClassifiedClipboardPayload(
                contentType: .rtf,
                contentHash: hash,
                textContent: text,
                metaSummary: "\(trimmed.count) 字符 · 富文本"
            )
        }

        return ClassifiedClipboardPayload(
            contentType: .text,
            contentHash: hash,
            textContent: text,
            metaSummary: "\(trimmed.count) 字符"
        )
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func detectSingleLineURLHost(_ trimmed: String) -> String? {
        guard !trimmed.contains("\n"), !trimmed.contains(" "), !trimmed.contains("\t") else { return nil }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return host
    }

    private static func looksLikeCode(_ text: String) -> Bool {
        let strongPrefixes = [
            "func ", "struct ", "class ", "enum ", "protocol ", "import ", "actor ",
            "const ", "let ", "var ", "def ", "async ", "export ", "interface ",
            "package ", "public ", "private ", "#!/", "SELECT ", "CREATE TABLE", "INSERT INTO"
        ]
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var score = 0

        for line in lines.prefix(12) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if strongPrefixes.contains(where: { t.hasPrefix($0) }) {
                score += 2
            }
            if t.hasSuffix("{") || t == "}" || t.hasSuffix(";") {
                score += 1
            }
            if t.contains("->") || t.contains("=>") || t.contains("::") || t.contains("==") || t.contains("!=") {
                score += 1
            }
            if t.hasPrefix("```") || t.hasPrefix("Error:") || t.hasPrefix("Traceback") {
                score += 2
            }
        }

        if (text.hasPrefix("{") && text.hasSuffix("}")) || (text.hasPrefix("[") && text.hasSuffix("]")) {
            if text.contains("\":") || text.contains("\" :") {
                score += 3
            }
        }

        return score >= 2
    }
}
