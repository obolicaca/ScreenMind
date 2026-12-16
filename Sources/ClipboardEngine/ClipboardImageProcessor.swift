import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pure CoreGraphics / ImageIO encoder for clipboard image normalization (PNG) and compact `<= 160px` JPEG thumbnails.
public enum ClipboardImageProcessor {
    public struct NormalizedImage: Equatable, Sendable {
        public let pngData: Data
        public let pixelSize: CGSize
        public let thumbJPEGData: Data?

        public init(pngData: Data, pixelSize: CGSize, thumbJPEGData: Data?) {
            self.pngData = pngData
            self.pixelSize = pixelSize
            self.thumbJPEGData = thumbJPEGData
        }
    }

    public static func normalizeImageData(
        _ rawData: Data,
        maxThumbnailPixels: Int = 160
    ) -> NormalizedImage? {
        guard !rawData.isEmpty,
              let source = CGImageSourceCreateWithData(rawData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }

        let pixelSize = CGSize(width: cgImage.width, height: cgImage.height)
        guard pixelSize.width > 0, pixelSize.height > 0 else { return nil }

        let pngData: Data
        if isPNG(rawData) {
            pngData = rawData
        } else if let encoded = encodePNG(cgImage) {
            pngData = encoded
        } else {
            return nil
        }

        let thumb = makeThumbnailJPEG(fromSource: source, maxPixelDimension: maxThumbnailPixels)
        return NormalizedImage(pngData: pngData, pixelSize: pixelSize, thumbJPEGData: thumb)
    }

    public static func makeThumbnailJPEG(
        from imageData: Data,
        maxPixelDimension: Int = 160,
        compressionQuality: CGFloat = 0.78
    ) -> Data? {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil) else { return nil }
        return makeThumbnailJPEG(
            fromSource: source,
            maxPixelDimension: maxPixelDimension,
            compressionQuality: compressionQuality
        )
    }

    private static func makeThumbnailJPEG(
        fromSource source: CGImageSource,
        maxPixelDimension: Int,
        compressionQuality: CGFloat = 0.78
    ) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: max(16, maxPixelDimension),
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let thumbCG = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let mutable = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutable,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let destProps: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: compressionQuality
        ]
        CGImageDestinationAddImage(dest, thumbCG, destProps as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutable as Data
    }

    private static func encodePNG(_ cgImage: CGImage) -> Data? {
        let mutable = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutable,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutable as Data
    }

    private static func isPNG(_ data: Data) -> Bool {
        data.count >= 8 && data.prefix(8).elementsEqual([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    }
}
