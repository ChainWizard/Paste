import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ImageProcessor {
    static let maximumEncodedBytes = 20 * 1024 * 1024
    static let maximumPixels = 40_000_000

    struct Result: Sendable {
        let original: Data
        let thumbnail: Data
        let width: Int
        let height: Int
    }

    /// Called by the repository actor, never by the UI thread.
    static func process(_ data: Data) throws -> Result {
        guard data.count <= maximumEncodedBytes else { throw HistoryFailure.contentTooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { throw HistoryFailure.invalidImage }
        guard width <= maximumPixels / height else { throw HistoryFailure.contentTooLarge }
        guard let original = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(width, height),
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 480,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { throw HistoryFailure.invalidImage }
        let encoded = try png(original)
        guard encoded.count <= maximumEncodedBytes else { throw HistoryFailure.contentTooLarge }
        return Result(original: encoded, thumbnail: try png(small), width: original.width, height: original.height)
    }

    private static func png(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw HistoryFailure.invalidImage
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw HistoryFailure.invalidImage }
        return data as Data
    }
}
