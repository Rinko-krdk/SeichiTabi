import Foundation
import ImageIO

nonisolated enum SpotPhotoEncoding {
    static func original(from data: Data) throws -> Data {
        _ = try ComparisonImageData.makePreview(from: data, maxPixels: 64)
        return data
    }
}
