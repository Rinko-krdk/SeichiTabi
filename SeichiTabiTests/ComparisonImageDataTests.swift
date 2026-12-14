import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SeichiTabi

struct ComparisonImageDataTests {
    @Test func previewDownsamplesLargeImages() throws {
        let data = try Self.jpeg(width: 4_000, height: 2_000, orientation: 1)
        let image = try ComparisonImageData.preview(from: data)
        #expect(image.width == 2_048)
        #expect(image.height == 1_024)
    }

    @Test func previewAppliesExifOrientation() throws {
        let data = try Self.jpeg(width: 80, height: 40, orientation: 6)
        let image = try ComparisonImageData.preview(from: data)
        #expect(image.width == 40)
        #expect(image.height == 80)
    }

    @Test func rejectsUnreadableData() {
        #expect(throws: ComparisonImageData.Failure.self) {
            try ComparisonImageData.preview(from: Data([1, 2, 3]))
        }
    }

    @Test func readsLocalCaptureDayAndActualCamera() throws {
        let data = try Self.jpeg(width: 80, height: 40, orientation: 1, metadata: [
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifDateTimeOriginal: "2026:12:24 00:01:00",
                kCGImagePropertyExifFocalLenIn35mmFilm: 24
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFMake: "Apple",
                kCGImagePropertyTIFFModel: "iPhone 17 Pro"
            ]
        ])
        let metadata = ComparisonImageData.metadata(from: data)
        #expect(metadata.date == "2026.12.24")
        #expect(metadata.camera == "iPhone 17 Pro · 24mm")
        let noMetadata = try Self.jpeg(width: 80, height: 40, orientation: 1)
        #expect(ComparisonImageData.metadata(from: noMetadata) == .init())
    }

    private static func jpeg(width: Int, height: Int, orientation: Int, metadata: [CFString: Any] = [:]) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.3, green: 0.5, blue: 0.7, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        )
        var properties = metadata
        properties[kCGImagePropertyOrientation] = orientation
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}

import CoreImage

extension ComparisonImageDataTests {
    @Test func fullResolutionExportPreservesCropAndOrientation() throws {
        let reference = try Self.jpeg(width: 120, height: 60, orientation: 1)
        let photo = try Self.jpeg(width: 600, height: 4200, orientation: 6,
                                  metadata: [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 35]])
        let retained = try ComparisonImageData.validatedOriginal(photo)
        #expect(retained == photo)
        let layout = try ComparisonShareImage.Layout(reference: reference, photo: photo, crop: .init(mode: .original))
        let url = try ComparisonShareImage.write(reference: reference, photo: retained, layout: layout,
                                                 order: .referenceFirst, footer: nil)
        defer { try? FileManager.default.removeItem(at: url) }
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.png.identifier)
        let info = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])
        #expect(info[kCGImagePropertyGPSDictionary as String] == nil)
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 4200)
        #expect(image.height == 2706)
        #expect(image.bitsPerComponent == 16)
        let cropped = try ComparisonShareImage.Layout(reference: reference, photo: photo, crop: .init(scale: 2))
        #expect(cropped.width == 600)
    }

    @Test func wideColorAndHDRInputs() throws {
        let context = CIContext()
        let image = CIImage(color: CIColor(red: 0.9, green: 0.3, blue: 0.1))
            .cropped(to: CGRect(x: 0, y: 0, width: 512, height: 256))
        for hdr in [false, true] {
            let space = try #require(CGColorSpace(name: hdr ? CGColorSpace.itur_2100_HLG : CGColorSpace.displayP3))
            let data = try #require(hdr
                ? context.pngRepresentation(of: image, format: .RGBA16, colorSpace: space)
                : context.heifRepresentation(of: image, format: .RGBA8, colorSpace: space))
            let original = try ComparisonImageData.validatedOriginal(data)
            #expect(original == data)
            let layout = try ComparisonShareImage.Layout(reference: data, photo: data, crop: .init())
            let url = try ComparisonShareImage.write(reference: data, photo: data, layout: layout,
                                                     order: .realPhotoFirst, footer: nil)
            defer { try? FileManager.default.removeItem(at: url) }
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(decoded.bitsPerComponent == 16)
            #expect(decoded.colorSpace?.name == (hdr ? CGColorSpace.itur_2100_PQ : space.name))
            let profile = try ComparisonImageData.Source(data)
            #expect(profile.isHDR == hdr)
            if !hdr { #expect(profile.isDisplayP3) }
        }
    }
}

extension ComparisonImageDataTests {
    @Test func gainMapHighlightsSurviveCropAndPNG() throws {
        let context = ComparisonImageData.context
        let bounds = CGRect(x: 0, y: 0, width: 512, height: 512)
        let base = CIImage(color: .white).cropped(to: bounds)
        let bright = base.applyingFilter("CIExposureAdjust", parameters: ["inputEV": 2])
        let p3 = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let data = try #require(context.heifRepresentation(of: base, format: .RGBA8,
                                                           colorSpace: p3, options: [.hdrImage: bright]))
        let source = try ComparisonImageData.Source(data)
        #expect(source.hasGainMap)
        #expect(source.image.contentHeadroom > 1)
        #expect(try ComparisonImageData.validatedOriginal(data) == data)
        let preview = try ComparisonImageData.preview(from: data, maxPixels: 128)
        let reference = try Self.jpeg(width: 256, height: 256, orientation: 1)
        #expect(try !ComparisonImageData.Source(reference).isHDR)
        let layout = try ComparisonShareImage.Layout(reference: reference, photo: data, crop: .init(scale: 2))
        let url = try ComparisonShareImage.write(reference: reference, photo: data, layout: layout,
                                                 order: .referenceFirst, footer: nil)
        defer { try? FileManager.default.removeItem(at: url) }
        let png = try ComparisonImageData.Source(Data(contentsOf: url))
        #expect(png.depth == 16)
        #expect(png.hdrTransfer)
        func red(_ image: CIImage, y: Int) -> Float {
            var pixel = [Float](repeating: 0, count: 4)
            context.render(image, toBitmap: &pixel, rowBytes: 16,
                           bounds: CGRect(x: 32, y: y, width: 1, height: 1), format: .RGBAf,
                           colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB))
            return pixel[0]
        }
        let input = red(source.image, y: 32)
        #expect(input > 1.5)
        #expect(abs(red(CIImage(cgImage: preview), y: 32) - input) < 0.1)
        #expect(abs(red(png.image, y: 32) - input) < 0.1)
        #expect(red(png.image, y: 320) <= 1.01)
    }
}
