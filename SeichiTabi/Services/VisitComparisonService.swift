import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

// CoreGraphics/CoreText keeps rendering independent of UIKit and host-testable.
nonisolated enum VisitComparisonService {
    enum Failure: LocalizedError {
        case missingPhotos, unreadable, renderFailed
        var errorDescription: String? {
            switch self {
            case .missingPhotos: return "A reference and a visit photo are required for comparison."
            case .unreadable: return "A comparison photo couldn't be read."
            case .renderFailed: return "The comparison couldn't be created. Please try again."
            }
        }
    }

    struct Layout {
        let reference: CGRect
        let visit: CGRect
        let metadata: CGRect
        let size: CGSize
    }

    // Equal widths, original aspect ratios, reference above visit. Coordinates are top-down.
    static func layout(reference: CGSize, visit: CGSize, metadataHeight: CGFloat) throws -> Layout {
        guard reference.width.isFinite, reference.height.isFinite, visit.width.isFinite, visit.height.isFinite,
              reference.width > 0, reference.height > 0, visit.width > 0, visit.height > 0,
              metadataHeight.isFinite, metadataHeight >= 0 else { throw Failure.unreadable }
        let width: CGFloat = 1200
        let first = CGRect(x: 0, y: 0, width: width, height: width * reference.height / reference.width)
        let second = CGRect(x: 0, y: first.maxY, width: width, height: width * visit.height / visit.width)
        let text = CGRect(x: 40, y: second.maxY + 28, width: width - 80, height: metadataHeight)
        let size = CGSize(width: width, height: ceil(text.maxY + 28))
        // Bound allocations for corrupt or pathological aspect ratios; never silently crop.
        guard size.height.isFinite, size.height <= 16_000 else { throw Failure.renderFailed }
        return Layout(reference: first, visit: second, metadata: text, size: size)
    }

    static func jpeg(referenceData: Data?, photoData: Data?, spotName: String,
                     date: Date, workTitle: String?) throws -> Data {
        guard let referenceData, let photoData else { throw Failure.missingPhotos }
        let reference = try decode(referenceData)
        let photo = try decode(photoData)
        let text = metadata(spotName: spotName, date: date, workTitle: workTitle)
        let framesetter = CTFramesetterCreateWithAttributedString(text)
        let suggested = CTFramesetterSuggestFrameSizeWithConstraints(framesetter, CFRange(), nil,
                                                                     CGSize(width: 1120, height: CGFloat.greatestFiniteMagnitude), nil)
        let layout = try layout(reference: CGSize(width: reference.width, height: reference.height),
                                visit: CGSize(width: photo.width, height: photo.height),
                                metadataHeight: ceil(suggested.height) + 8)
        guard let context = CGContext(data: nil, width: Int(layout.size.width), height: Int(layout.size.height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failure.renderFailed }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: layout.size))
        func bottomUp(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX, y: layout.size.height - rect.maxY, width: rect.width, height: rect.height)
        }
        context.interpolationQuality = CGInterpolationQuality.high
        context.draw(reference, in: bottomUp(layout.reference))
        context.draw(photo, in: bottomUp(layout.visit))
        let path = CGPath(rect: bottomUp(layout.metadata), transform: nil)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(), path, nil)
        CTFrameDraw(frame, context)
        guard let image = context.makeImage() else { throw Failure.renderFailed }
        let result = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(result, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw Failure.renderFailed
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.renderFailed }
        return result as Data
    }

    static func writeTemporaryJPEG(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SeichiTabi-comparison-\(UUID().uuidString).jpg")
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func decode(_ data: Data) throws -> CGImage {
        let normalized = try SpotPhotoEncoding.jpeg(from: data)
        guard let source = CGImageSourceCreateWithData(normalized as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure.unreadable }
        return image
    }

    private static func metadata(spotName: String, date: Date, workTitle: String?) -> CFAttributedString {
        let dateText = date.formatted(date: .abbreviated, time: .omitted)
        let lines = [spotName, workTitle?.trimmingCharacters(in: .whitespacesAndNewlines), dateText]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
        let font = CTFontCreateUIFontForLanguage(.system, 32, nil)!
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1)
        ]
        return NSAttributedString(string: lines, attributes: attributes) as CFAttributedString
    }
}
