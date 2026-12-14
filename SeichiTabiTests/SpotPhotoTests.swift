import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct SpotPhotoTests {
    private enum Failure: Error { case simulated }
    private let schema = Schema([Guide.self, GuidePlace.self, SavedPlace.self, VisitLog.self])

    @Test func importPreservesPickerBytes() throws {
        let context = try #require(CGContext(data: nil, width: 2000, height: 1000, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 2000, height: 1000))
        let image = try #require(context.makeImage())
        let original = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(original, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        let imported = try ComparisonImageData.validatedOriginal(original as Data)
        #expect(imported == original as Data)
    }

    @Test func unreadableInputIsRejected() {
        #expect(throws: ComparisonImageData.Failure.self) {
            try ComparisonImageData.validatedOriginal(Data([1, 2, 3]))
        }
    }

    @Test func photoPersistsAcrossReopenThenDeletesWithPlace() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Photos.store")
        let data = Data(repeating: 47, count: 300_000)
        let identifier: UUID
        do {
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(container)
            let place = try SavedPlaceService().create(
                PlaceDraft(name: "Place", address: "Tokyo", coordinate: .init(latitude: 35, longitude: 139),
                           note: "", isFavorite: false, photoData: data),
                in: context
            )
            identifier = place.id
        }

        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let reader = ModelContext(reopened)
        let place = try #require(reader.fetch(FetchDescriptor<SavedPlace>()).first { $0.id == identifier })
        #expect(place.photoData == data)
        try SavedPlaceService().delete(place, in: reader)
        #expect(try ModelContext(reopened).fetchCount(FetchDescriptor<SavedPlace>()) == 0)
    }

    @Test func failedPhotoReplacementKeepsOriginal() throws {
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let place = try SavedPlaceService().create(
            PlaceDraft(name: "Place", address: "", coordinate: .init(latitude: 35, longitude: 139),
                       note: "", isFavorite: false, photoData: Data([1, 2, 3])),
            in: context
        )
        let failing = SavedPlaceService(persist: { _ in throw Failure.simulated })
        #expect(throws: Failure.self) {
            try failing.update(place, change: .photo(Data([4, 5, 6])), in: context)
        }
        #expect(place.photoData == Data([1, 2, 3]))
    }
}
