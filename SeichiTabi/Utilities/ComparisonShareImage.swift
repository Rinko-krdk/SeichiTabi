import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import os

nonisolated enum ComparisonShareImage {
    enum Failure: LocalizedError {
        case memory, encode
        var errorDescription: String? {
            switch self {
            case .memory: "Not enough memory for a full-resolution comparison. Close other apps and try again."
            case .encode: "Could not save the full-resolution PNG. Check available storage and try again."
            }
        }
    }

    struct Layout: Sendable {
        let width: Int
        let photoHeight: Int
        let referenceHeight: Int
        let geometry: ComparisonCrop.Geometry
        let sourcePixels: Double

        init(reference: Data, photo: Data, crop: ComparisonCrop) throws {
            let real = try Self.size(photo)
            let anime = try Self.size(reference)
            let frame = crop.geometry(photoRatio: real.height / real.width,
                                      referenceRatio: anime.height / anime.width)
            geometry = frame
            width = max(1, Int((real.width / frame.imageWidth).rounded(.down)))
            photoHeight = max(1, Int((CGFloat(width) * frame.height).rounded()))
            referenceHeight = max(1, Int((CGFloat(width) * anime.height / anime.width).rounded()))
            sourcePixels = real.width * real.height + anime.width * anime.height
            try checkMemory(extraHeight: 0)
        }

        func checkMemory(extraHeight: Int) throws {
            let pixels = Double(width) * Double(photoHeight + referenceHeight + extraHeight + divider)
            #if os(iOS)
            let available = Double(os_proc_available_memory())
            #else
            let available = Double(ProcessInfo.processInfo.physicalMemory)
            #endif
            guard pixels * 16 + sourcePixels * 8 < available * 0.8 else { throw Failure.memory }
        }

        var divider: Int { max(1, Int((Double(width) * 0.0015).rounded())) }

        private static func size(_ data: Data) throws -> CGSize {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
                  let w = info[kCGImagePropertyPixelWidth as String] as? Int,
                  let h = info[kCGImagePropertyPixelHeight as String] as? Int,
                  w > 0, h > 0, w <= Int(Int32.max), h <= Int(Int32.max) else {
                throw ComparisonImageData.Failure.unreadable
            }
            let orientation = info[kCGImagePropertyOrientation as String] as? Int ?? 1
            return orientation >= 5 ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
        }
    }

    static func write(reference: Data, photo: Data, layout: Layout,
                      order: ComparePhotosState.ImageOrder, footer: CGImage?) throws -> URL {
        let bottom = footer?.height ?? 0
        try layout.checkMemory(extraHeight: bottom)
        let source = try ComparisonImageData.Source(photo)
        let real = source.image
        guard let anime = CIImage(data: reference, options: [.applyOrientationProperty: true]) else {
            throw ComparisonImageData.Failure.unreadable
        }
        let width = CGFloat(layout.width)
        let height = bottom + layout.photoHeight + layout.divider + layout.referenceHeight
        let bounds = CGRect(x: 0, y: 0, width: layout.width, height: height)
        let realY = bottom + (order == .referenceFirst ? 0 : layout.referenceHeight + layout.divider)
        let animeY = bottom + (order == .referenceFirst ? layout.photoHeight + layout.divider : 0)
        func layer(_ image: CIImage, y: Int, height: Int, realPhoto: Bool) -> CIImage {
            let rect = CGRect(x: 0, y: y, width: layout.width, height: height)
            let offset = realPhoto ? layout.geometry.offset : .zero
            let scale = realPhoto ? 1 : width / image.extent.width
            let x = rect.midX + offset.x * width - image.extent.midX * scale
            let yOrigin = rect.midY - offset.y * width - image.extent.midY * scale
            return image.clampedToExtent()
                .transformed(by: CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                                   tx: x.rounded(), ty: yOrigin.rounded()))
                .cropped(to: rect)
        }
        var result = CIImage(color: .white).cropped(to: bounds)
        result = layer(real, y: realY, height: layout.photoHeight, realPhoto: true).composited(over: result)
        result = layer(anime, y: animeY, height: layout.referenceHeight, realPhoto: false).composited(over: result)
        if let footer { result = CIImage(cgImage: footer).composited(over: result) }
        let hdr = source.isHDR
        let rgb = real.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
        let space = hdr ? CGColorSpace(name: CGColorSpace.itur_2100_PQ) : rgb ?? CGColorSpace(name: CGColorSpace.sRGB)
        let context = ComparisonImageData.context
        guard let space, let output = context.createCGImage(result, from: bounds, format: .RGBA16,
                                                            colorSpace: space) else { throw Failure.memory }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Comparison-\(UUID()).png")
        guard let target = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw Failure.encode }
        CGImageDestinationAddImage(target, output, nil)
        guard CGImageDestinationFinalize(target) else {
            try? FileManager.default.removeItem(at: url)
            throw Failure.encode
        }
        if hdr {
            guard let decoded = CIImage(contentsOf: url),
                  let profile = decoded.colorSpace, CGColorSpaceUsesITUR_2100TF(profile),
                  let png = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let info = CGImageSourceCopyPropertiesAtIndex(png, 0, nil) as? [String: Any],
                  info[kCGImagePropertyDepth as String] as? Int == 16 else {
                try? FileManager.default.removeItem(at: url)
                throw ComparisonImageData.Failure.hdr
            }
        }
        return url
    }
}
