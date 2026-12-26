import AppKit
import CoreGraphics
import Foundation
import ImageIO
import ScreenMindCore
import UniformTypeIdentifiers

public enum CaptureMode: String, Sendable {
    case area
    case window
    case fullScreen
}

public enum AnnotationToolKind: String, CaseIterable, Sendable, Identifiable {
    case shape
    case lineArrow
    case pen
    case highlighter
    case gaussianBlur
    case stepCounter
    case text
    case eraser

    public var id: String { rawValue }
}

public enum ColorCopyFormat: String, CaseIterable, Codable, Sendable {
    case hex
    case rgb

    public mutating func toggle() {
        self = (self == .hex) ? .rgb : .hex
    }
}

public struct SampledColor: Equatable, Sendable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8
    public let alpha: UInt8
    public let pixelPoint: CGPoint

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255, pixelPoint: CGPoint = .zero) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
        self.pixelPoint = pixelPoint
    }

    public var hexString: String {
        String(format: "#%02X%02X%02X", red, green, blue)
    }

    public var rgbString: String {
        "rgb(\(red), \(green), \(blue))"
    }

    public func formatted(as format: ColorCopyFormat) -> String {
        switch format {
        case .hex: hexString
        case .rgb: rgbString
        }
    }

    public var nsColor: NSColor {
        NSColor(
            srgbRed: CGFloat(red) / 255.0,
            green: CGFloat(green) / 255.0,
            blue: CGFloat(blue) / 255.0,
            alpha: CGFloat(alpha) / 255.0
        )
    }
}

public struct CaptureRegionDescriptor: Equatable, Codable, Sendable {
    public let displayID: CGDirectDisplayID
    /// Global AppKit screen coordinates (origin bottom-left of primary screen, points).
    public let appKitRect: CGRect
    /// Display-local AppKit coordinates (origin bottom-left of this display, points).
    public let displayLocalRect: CGRect
    public let backingScaleFactor: CGFloat

    public init(
        displayID: CGDirectDisplayID,
        appKitRect: CGRect,
        displayLocalRect: CGRect,
        backingScaleFactor: CGFloat
    ) {
        self.displayID = displayID
        self.appKitRect = appKitRect
        self.displayLocalRect = displayLocalRect
        self.backingScaleFactor = backingScaleFactor
    }

    public var pixelSize: CGSize {
        CGSize(
            width: max(1, (displayLocalRect.width * backingScaleFactor).rounded()),
            height: max(1, (displayLocalRect.height * backingScaleFactor).rounded())
        )
    }
}

public struct DetectedWindowInfo: Identifiable, Equatable, Sendable {
    public let id: CGWindowID
    public let ownerName: String
    public let title: String
    /// Global AppKit screen coordinates (origin bottom-left of primary screen, points).
    public let appKitFrame: CGRect
    public let displayID: CGDirectDisplayID

    public init(
        id: CGWindowID,
        ownerName: String,
        title: String,
        appKitFrame: CGRect,
        displayID: CGDirectDisplayID
    ) {
        self.id = id
        self.ownerName = ownerName
        self.title = title
        self.appKitFrame = appKitFrame
        self.displayID = displayID
    }
}

public struct DisplaySnapshot: Identifiable, @unchecked Sendable {
    public let id: CGDirectDisplayID
    /// Global AppKit frame of this display in points.
    public let appKitFrame: CGRect
    public let backingScaleFactor: CGFloat
    public let cgImage: CGImage
    /// Visible windows intersecting this display, ordered front-to-back (z-order).
    public let windows: [DetectedWindowInfo]

    public init(
        id: CGDirectDisplayID,
        appKitFrame: CGRect,
        backingScaleFactor: CGFloat,
        cgImage: CGImage,
        windows: [DetectedWindowInfo]
    ) {
        self.id = id
        self.appKitFrame = appKitFrame
        self.backingScaleFactor = backingScaleFactor
        self.cgImage = cgImage
        self.windows = windows
    }
}

public struct CapturedImageAsset: @unchecked Sendable {
    public let cgImage: CGImage
    public let logicalSize: CGSize
    public let backingScaleFactor: CGFloat
    public let region: CaptureRegionDescriptor?
    public let sourceTitle: String?
    public let capturedAt: Date

    public init(
        cgImage: CGImage,
        logicalSize: CGSize,
        backingScaleFactor: CGFloat = 2.0,
        region: CaptureRegionDescriptor? = nil,
        sourceTitle: String? = nil,
        capturedAt: Date = Date()
    ) {
        self.cgImage = cgImage
        self.logicalSize = logicalSize
        self.backingScaleFactor = backingScaleFactor
        self.region = region
        self.sourceTitle = sourceTitle
        self.capturedAt = capturedAt
    }

    public var pixelSize: CGSize {
        CGSize(width: cgImage.width, height: cgImage.height)
    }

    public func pngData() -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return data as Data
    }

    public func jpegData(compressionQuality: Double = 0.90) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: compressionQuality
        ]
        CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return data as Data
    }

    public func makeNSImage() -> NSImage {
        NSImage(cgImage: cgImage, size: logicalSize)
    }
}

public enum ImageExportFormat: String, Sendable, Equatable {
    case png
    case jpeg

    public var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpeg: return "jpg"
        }
    }

    public var contentType: UTType {
        switch self {
        case .png: return .png
        case .jpeg: return .jpeg
        }
    }
}

public struct CaptureOutcome: Sendable {
    public let pixelSize: CGSize
    public let mode: CaptureMode
    public let capturedAt: Date

    public init(pixelSize: CGSize, mode: CaptureMode, capturedAt: Date = Date()) {
        self.pixelSize = pixelSize
        self.mode = mode
        self.capturedAt = capturedAt
    }
}

/// Cross-engine completion events produced by Capture / Pin flows and routed exclusively by `AppCoordinator`.
public enum CaptureCompletionAction: @unchecked Sendable {
    case pinAndCopy(CapturedImageAsset)
    case pinOnly(CapturedImageAsset)
    case copyOnly(CapturedImageAsset)
    case saveLocal(CapturedImageAsset, overrideMode: ExportSaveMode?, format: ImageExportFormat = .png)
    case handoffOCR(CapturedImageAsset)
    case handoffAI(CapturedImageAsset)
    case handoffRecorder(CaptureRegionDescriptor)
    case pickedColor(SampledColor, format: ColorCopyFormat)
    case scrollCaptureRequested(CaptureRegionDescriptor)
    case cancelled
}
