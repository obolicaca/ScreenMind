import AppKit
import ApplicationServices
import Carbon
import Foundation
import ScreenMindStorage

public enum AutoPasteResult: Equatable, Sendable {
    case pasted
    case copiedFallbackRequiresAccessibility
}

public protocol PasteboardWriting: Sendable {
    @discardableResult
    func writeText(_ text: String, includeInternalMarker: Bool) async -> Int

    @discardableResult
    func writeImage(pngData: Data, fallbackText: String?, includeInternalMarker: Bool) async -> Int

    @discardableResult
    func writeFilePaths(_ paths: [String], plainTextOnly: Bool, includeInternalMarker: Bool) async -> Int
}

public final class SystemPasteboardWriter: PasteboardWriting {
    public init() {}

    @discardableResult
    public func writeText(_ text: String, includeInternalMarker: Bool) async -> Int {
        await MainActor.run {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            if includeInternalMarker {
                pb.setData(Data([1]), forType: NSPasteboard.PasteboardType(ClipboardPrivacyFilter.internalSelfWritePasteboardType))
            }
            return pb.changeCount
        }
    }

    @discardableResult
    public func writeImage(pngData: Data, fallbackText: String?, includeInternalMarker: Bool) async -> Int {
        await MainActor.run {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setData(pngData, forType: .png)
            if let image = NSImage(data: pngData), let tiff = image.tiffRepresentation {
                pb.setData(tiff, forType: .tiff)
            }
            if let fallbackText, !fallbackText.isEmpty {
                pb.setString(fallbackText, forType: .string)
            }
            if includeInternalMarker {
                pb.setData(Data([1]), forType: NSPasteboard.PasteboardType(ClipboardPrivacyFilter.internalSelfWritePasteboardType))
            }
            return pb.changeCount
        }
    }

    @discardableResult
    public func writeFilePaths(_ paths: [String], plainTextOnly: Bool, includeInternalMarker: Bool) async -> Int {
        await MainActor.run {
            let pb = NSPasteboard.general
            pb.clearContents()
            if plainTextOnly {
                pb.setString(paths.joined(separator: "\n"), forType: .string)
            } else {
                let urls = paths.map { NSURL(fileURLWithPath: $0) }
                pb.writeObjects(urls)
                pb.setString(paths.joined(separator: "\n"), forType: .string)
            }
            if includeInternalMarker {
                pb.setData(Data([1]), forType: NSPasteboard.PasteboardType(ClipboardPrivacyFilter.internalSelfWritePasteboardType))
            }
            return pb.changeCount
        }
    }
}

public protocol PasteKeyDispatching: Sendable {
    func isAccessibilityTrusted() -> Bool
    func dispatchCommandV() async
}

public final class SystemPasteKeyDispatcher: PasteKeyDispatching {
    public init() {}

    public func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    public func dispatchCommandV() async {
        await MainActor.run {
            guard let source = CGEventSource(stateID: .combinedSessionState) else { return }
            let vKeyCode = CGKeyCode(kVK_ANSI_V)
            if let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
               let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) {
                keyDown.flags = .maskCommand
                keyUp.flags = .maskCommand
                keyDown.post(tap: .cghidEventTap)
                keyUp.post(tap: .cghidEventTap)
            }
        }
    }
}

/// Writes clipboard records cleanly back to `NSPasteboard` (marked to prevent self-capture loops)
/// and performs Accessibility-guarded `⌘V` auto-paste with graceful fallback (`FR-02.6`).
public struct AutoPastePerformer: Sendable {
    public let writer: any PasteboardWriting
    public let keyDispatcher: any PasteKeyDispatching

    public init(
        writer: any PasteboardWriting = SystemPasteboardWriter(),
        keyDispatcher: any PasteKeyDispatching = SystemPasteKeyDispatcher()
    ) {
        self.writer = writer
        self.keyDispatcher = keyDispatcher
    }

    public func writeItemToPasteboard(
        _ record: ClipboardRecord,
        mediaData: Data?,
        plainTextOnly: Bool
    ) async -> Int {
        if plainTextOnly {
            let text = record.textContent ?? record.ocrText ?? ""
            return await writer.writeText(text, includeInternalMarker: true)
        }

        switch record.contentType {
        case ClipboardContentType.image.rawValue:
            if let mediaData, !mediaData.isEmpty {
                return await writer.writeImage(
                    pngData: mediaData,
                    fallbackText: record.ocrText,
                    includeInternalMarker: true
                )
            }
            return await writer.writeText(record.ocrText ?? "", includeInternalMarker: true)

        case ClipboardContentType.file.rawValue:
            let paths = (record.textContent ?? "")
                .split(separator: "\n")
                .map(String.init)
                .filter { !$0.isEmpty }
            return await writer.writeFilePaths(paths, plainTextOnly: false, includeInternalMarker: true)

        default:
            return await writer.writeText(record.textContent ?? record.ocrText ?? "", includeInternalMarker: true)
        }
    }

    public func performPaste(
        for record: ClipboardRecord,
        mediaData: Data?,
        plainTextOnly: Bool,
        beforeKeyPress: (@Sendable () async -> Void)?
    ) async -> (result: AutoPasteResult, changeCount: Int) {
        let changeCount = await writeItemToPasteboard(record, mediaData: mediaData, plainTextOnly: plainTextOnly)

        guard keyDispatcher.isAccessibilityTrusted() else {
            return (.copiedFallbackRequiresAccessibility, changeCount)
        }

        await beforeKeyPress?()
        await keyDispatcher.dispatchCommandV()
        return (.pasted, changeCount)
    }
}
