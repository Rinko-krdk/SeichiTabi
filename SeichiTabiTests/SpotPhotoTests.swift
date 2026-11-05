import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import SwiftData
import Testing
@testable import SeichiTabi

// Snapshot of the schema with spot notes, before local photo data.
enum BeforeSpotPhotoSchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 6, 0) }
    static var models: [any PersistentModel.Type] { [PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self] }

    @Model
    class PilgrimagePlan {
        // SwiftData will automatically handle UUID generation if we don't specify,
        // but explicitly declaring it is a great practice.
        @Relationship(deleteRule: .cascade) // If a plan is deleted, its spots should be deleted too
        var spots: [PilgrimageSpot]
        var id: UUID
        var animeTitle: String
        var destination: String
        var date: Date // Using real Date object instead of String for powerful scheduling
        var note: String?
        var isCompleted: Bool // The powerhouse for SwiftData queries
        var hasStarted: Bool = false
        var coverImageURL: String?

        // 3. Elegant Mapping: Convert the backend Bool to your frontend PlanStatus tag
        var status: PlanStatus {
            get { isCompleted ? .completed : (hasStarted ? .ongoing : .pending) }
            set {
                isCompleted = newValue == .completed
                hasStarted = newValue != .pending
            }
        }

        // Designated initializer for SwiftData
        init(animeTitle: String, destination: String, date: Date, note: String? = nil, isCompleted: Bool = false, coverImageURL: String? = nil) {
            self.id = UUID()
            self.animeTitle = animeTitle
            self.destination = destination
            self.date = date
            self.isCompleted = isCompleted
            self.note = note
            self.spots = [] // Initialize an empty array for spots
            self.coverImageURL = coverImageURL
        }
    }

    @Model
    final class PilgrimageSpot {
        var name: String
        var address: String
        var note: String?
        var latitude: Double
        var longitude: Double
        var isFavorite: Bool
        var isVisited: Bool
        var imageURL: String?
        var anitabiBangumiID: Int?
        var anitabiPointID: String?
        var sourceAnimeTitle: String?
        var anitabiOrigin: String?
        var anitabiOriginURL: String?
        @Relationship(deleteRule: .cascade, inverse: \VisitLog.spot)
        var visitLogs: [VisitLog]

        init(name: String, address: String, latitude: Double, longitude: Double, isFavorite: Bool = false, isVisited: Bool = false, imageURL: String? = nil) {
            self.name = name
            self.address = address
            self.latitude = latitude
            self.longitude = longitude
            self.isFavorite = isFavorite
            self.isVisited = isVisited
            self.imageURL = imageURL
            self.visitLogs = []
        }
    }

    @Model
    final class VisitLog {
        var id: UUID
        var date: Date
        var notes: String?
        var spot: PilgrimageSpot

        init(date: Date, notes: String? = nil, spot: PilgrimageSpot) {
            self.id = UUID()
            self.date = date
            self.notes = notes
            self.spot = spot
        }
    }

}


@MainActor
struct SpotPhotoTests {
    private enum Failure: Error { case simulated }
    @Test func oldStoreRetainsNotesSourcesAndLogsThenSupportsLocalPhoto() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "Photos.store")
        do {
            let schema = Schema(versionedSchema: BeforeSpotPhotoSchema.self)
            let store = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(store)
            let plan = BeforeSpotPhotoSchema.PilgrimagePlan(animeTitle: "Trip", destination: "Tokyo", date: Date())
            let spot = BeforeSpotPhotoSchema.PilgrimageSpot(name: "Place", address: "Tokyo", latitude: 35, longitude: 139, imageURL: "https://example.com/old.jpg")
            spot.note = "Keep note"; spot.anitabiBangumiID = 7; spot.anitabiPointID = "a"
            spot.visitLogs = [BeforeSpotPhotoSchema.VisitLog(date: Date(), notes: "Visit", spot: spot)]
            plan.spots = [spot]; context.insert(plan); try context.save()
        }
        let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let context = ModelContext(store)
        let plan = try #require(context.fetch(FetchDescriptor<PilgrimagePlan>()).first)
        let spot = try #require(plan.spots.first)
        #expect(spot.photoData == nil && spot.note == "Keep note" && spot.visitLogs.count == 1)
        #expect(spot.anitabiBangumiID == 7 && spot.imageURL == "https://example.com/old.jpg")
        // Exercise external binary storage with a payload larger than an inline thumbnail.
        let data = Data(repeating: 47, count: 300_000)
        let draft = SpotDraft(name: spot.name, address: spot.address, coordinate: SpotCoordinate(latitude: 35, longitude: 139), isFavorite: false, isVisited: true, note: spot.note, photoData: data)
        try SpotSaveService().update(spot, with: draft, in: context)
        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let reader = ModelContext(reopened)
        let loaded = try #require(reader.fetch(FetchDescriptor<PilgrimageSpot>()).first)
        #expect(loaded.photoData == data && loaded.note == "Keep note" && loaded.visitLogs.count == 1)
        try PilgrimageDeleteService().delete(try #require(reader.fetch(FetchDescriptor<PilgrimagePlan>()).first), in: reader)
        #expect(try ModelContext(reopened).fetchCount(FetchDescriptor<PilgrimageSpot>()) == 0)
        #expect(try ModelContext(reopened).fetchCount(FetchDescriptor<VisitLog>()) == 0)
    }

    @Test func photoAddFailureRetryReplacementAndRemoval() throws {
        let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(store)
        context.autosaveEnabled = false
        let plan = PilgrimagePlan(animeTitle: "Trip", destination: "Tokyo", date: Date())
        context.insert(plan); try context.save()
        let draft = SpotDraft(name: "Place", address: "Tokyo", coordinate: SpotCoordinate(latitude: 35, longitude: 139), isFavorite: false, isVisited: false, photoData: Data([1,2,3]))
        let failing = SpotSaveService(persist: { _ in throw Failure.simulated })
        #expect(throws: Failure.self) { try failing.add(draft, to: plan, in: context) }
        #expect(plan.spots.isEmpty)
        try SpotSaveService().add(draft, to: plan, in: context)
        let spot = try #require(plan.spots.first)
        var changed = draft; changed.photoData = Data([4,5,6])
        #expect(throws: Failure.self) { try failing.update(spot, with: changed, in: context) }
        #expect(spot.photoData == draft.photoData)
        try SpotSaveService().update(spot, with: changed, in: context)
        changed.photoData = nil
        #expect(throws: Failure.self) { try failing.update(spot, with: changed, in: context) }
        #expect(spot.photoData == Data([4,5,6]))
        try SpotSaveService().update(spot, with: changed, in: context)
        #expect(try ModelContext(store).fetch(FetchDescriptor<PilgrimageSpot>()).first?.photoData == nil)
    }

    @Test func largePhotoIsConvertedToBoundedJPEG() throws {
        let context = try #require(CGContext(data: nil, width: 2000, height: 1000, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 2000, height: 1000))
        let image = try #require(context.makeImage())
        let original = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(original, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        let jpeg = try SpotPhotoEncoding.jpeg(from: original as Data)
        let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(decoded.width == 1600 && decoded.height == 800)
        #expect((CGImageSourceGetType(source) as String?) == UTType.jpeg.identifier)
    }

    @Test func unreadableAndOversizedInputsAreRejected() {
        #expect(throws: SpotPhotoEncoding.Failure.self) { try SpotPhotoEncoding.jpeg(from: Data([1,2,3])) }
        #expect(throws: SpotPhotoEncoding.Failure.self) { try SpotPhotoEncoding.jpeg(from: Data(repeating: 0, count: 30 * 1024 * 1024 + 1)) }
    }
}
