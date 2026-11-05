import Foundation
import ImageIO
import UniformTypeIdentifiers

nonisolated enum SpotPhotoEncoding {
    enum Failure: LocalizedError {
        case tooLarge, unreadable
        var errorDescription: String? {
            switch self {
            case .tooLarge: return "This photo is too large. Choose an image smaller than 30 MB."
            case .unreadable: return "This photo couldn't be read. Please choose another image."
            }
        }
    }

    static func jpeg(from data: Data, maxPixelSize: Int = 1600) throws -> Data {
        guard data.count <= 30 * 1024 * 1024 else { throw Failure.tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixelSize),
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { throw Failure.unreadable }
        let result = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(result, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw Failure.unreadable
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.unreadable }
        return result as Data
    }
}
