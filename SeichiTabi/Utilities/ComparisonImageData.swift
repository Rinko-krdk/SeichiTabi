import CoreImage
import CoreGraphics
import Foundation
import ImageIO

/// Validates image bytes and produces bounded, orientation-correct display images.
///
/// The caller keeps the original `Data` for export; no re-encoded copy replaces it.
nonisolated enum ComparisonImageData {
    enum Failure: LocalizedError, Equatable {
        case unreadable, hdr

        var errorDescription: String? {
            switch self {
            case .hdr: "HDR could not be preserved on this device. Try another photo or device."
            case .unreadable: "This image couldn't be read. Please choose another image."
            }
        }
    }

    /// A sendable wrapper that lets decoding run off the main actor.
    struct Preview: @unchecked Sendable {
        let image: CGImage
    }

    /// Confirm the picker bytes decode, then retain the exact original for storage and export.
    static func validatedOriginal(_ data: Data) throws -> Data {
        _ = try makePreview(from: data, maxPixels: 64)
        return data
    }

    static func preview(from data: Data, maxPixels: Int = 2_048) throws -> CGImage {
        try makePreview(from: data, maxPixels: maxPixels).image
    }

    struct Source {
        let image: CIImage
        let hasGainMap: Bool
        let hdrTransfer: Bool
        let isDisplayP3: Bool
        let depth: Int
        var isHDR: Bool { hasGainMap || hdrTransfer || image.contentHeadroom > 1 }

        init(_ data: Data) throws {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
                  let base = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
                throw Failure.unreadable
            }
            depth = properties[kCGImagePropertyDepth as String] as? Int ?? 0
            isDisplayP3 = base.colorSpace?.name == CGColorSpace.displayP3
            hdrTransfer = base.colorSpace.map { CGColorSpaceUsesITUR_2100TF($0) } ?? false
            hasGainMap = [kCGImageAuxiliaryDataTypeHDRGainMap, kCGImageAuxiliaryDataTypeISOGainMap]
                .contains { CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, $0) != nil }
            if hasGainMap {
                guard let expanded = CIImage(data: data, options: [.applyOrientationProperty: true, .expandToHDR: true]),
                      expanded.contentHeadroom > 1 || hdrTransfer else { throw Failure.hdr }
                image = expanded
            } else {
                image = base
            }
        }
    }

    static let context = CIContext(options: [
        .cacheIntermediates: false, .workingFormat: CIFormat.RGBAh,
        .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearITUR_2020)!
    ])

    static func makePreview(from data: Data, maxPixels: Int = 2_048) throws -> Preview {
        let source = try Source(data)
        if source.isHDR {
            let extent = source.image.extent
            let scale = min(1, CGFloat(max(1, maxPixels)) / max(extent.width, extent.height))
            let scaled = source.image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            guard let space = CGColorSpace(name: CGColorSpace.itur_2100_PQ),
                  let image = context.createCGImage(scaled, from: scaled.extent.integral,
                                                    format: .RGBA16, colorSpace: space) else { throw Failure.hdr }
            return Preview(image: image)
        }
        guard let original = CGImageSourceCreateWithData(data as CFData, nil),
              let image = AtlasArtwork.thumbnail(from: original, maxPixels: max(1, maxPixels)) else {
            throw Failure.unreadable
        }
        return Preview(image: image)
    }
}

extension ComparisonImageData {
    nonisolated struct CaptureMetadata: Equatable, Sendable {
        var date: String?
        var camera: String?
    }

    static func metadata(from data: Data) -> CaptureMetadata {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else {
            return CaptureMetadata()
        }
        let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        let tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        let original = exif[kCGImagePropertyExifDateTimeOriginal as String] as? String
        let iptc = properties[kCGImagePropertyIPTCDictionary as String] as? [String: Any]
        let created = iptc?[kCGImagePropertyIPTCDateCreated as String] as? String
        let make = clean(tiff[kCGImagePropertyTIFFMake as String])
        let model = clean(tiff[kCGImagePropertyTIFFModel as String])
        let camera: String?
        if let make, let model, make.caseInsensitiveCompare("Apple") != .orderedSame,
           !model.lowercased().hasPrefix(make.lowercased()) {
            camera = "\(make) \(model)"
        } else {
            camera = model ?? make
        }
        let focal = (exif[kCGImagePropertyExifFocalLenIn35mmFilm as String] as? NSNumber)?.intValue
        let lens = focal.flatMap { $0 > 0 ? "\($0)mm" : nil }
        let description = [camera, lens].compactMap { $0 }.joined(separator: " · ")
        return CaptureMetadata(date: captureDay(original) ?? captureDay(created),
                               camera: description.isEmpty ? nil : description)
    }

    private static func clean(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        return text
    }

    private static func captureDay(_ value: String?) -> String? {
        guard let value else { return nil }
        let day = String(value.prefix(10))
        let digits = day.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd"
        guard digits.count == 8, let date = formatter.date(from: digits),
              formatter.string(from: date) == digits else { return nil }
        formatter.dateFormat = "yyyy.MM.dd"
        return formatter.string(from: date)
    }
}
