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
        let cameraJPEG = try SpotPhotoEncoding.jpeg(from: original as Data, maxPixelSize: 3000)
        let cameraSource = try #require(CGImageSourceCreateWithData(cameraJPEG as CFData, nil))
        let cameraImage = try #require(CGImageSourceCreateImageAtIndex(cameraSource, 0, nil))
        #expect(cameraImage.width == 2000 && cameraImage.height == 1000)
    }

    @Test func unreadableAndOversizedInputsAreRejected() {
        #expect(throws: SpotPhotoEncoding.Failure.self) { try SpotPhotoEncoding.jpeg(from: Data([1,2,3])) }
        #expect(throws: SpotPhotoEncoding.Failure.self) { try SpotPhotoEncoding.jpeg(from: Data(repeating: 0, count: 30 * 1024 * 1024 + 1)) }
    }
}

// Production schema at 42728e9, before camera reference and record photo fields.
enum BeforeCameraSchema: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 7, 0) }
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
        @Attribute(.externalStorage) var photoData: Data?
        var anitabiBangumiID: Int?
        var anitabiPointID: String?
        var sourceAnimeTitle: String?
        var anitabiOrigin: String?
        var anitabiOriginURL: String?

        var anitabiSourceKey: AnitabiSourceKey? {
            guard let anitabiBangumiID, let anitabiPointID else { return nil }
            return AnitabiSourceKey(bangumiID: anitabiBangumiID, pointID: anitabiPointID)
        }

        @Relationship(deleteRule: .cascade, inverse: \VisitLog.spot)
        var visitLogs: [VisitLog]

        init(name: String, address: String, latitude: Double, longitude: Double, isFavorite: Bool = false, isVisited: Bool = false, imageURL: String? = nil, anitabiBangumiID: Int? = nil, anitabiPointID: String? = nil, sourceAnimeTitle: String? = nil) {
            self.name = name
            self.address = address
            self.latitude = latitude
            self.longitude = longitude
            self.isFavorite = isFavorite
            self.isVisited = isVisited
            self.imageURL = imageURL
            self.anitabiBangumiID = anitabiBangumiID
            self.anitabiPointID = anitabiPointID
            self.sourceAnimeTitle = sourceAnimeTitle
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

extension SpotPhotoTests {
    @Test func oneShotFocusDoesNotBecomeManualSelection() throws {
        var selection = CameraFocusSelection()
        var snapshot = CameraControlSnapshot(supportsPointFocus: true, supportsManualFocus: true)
        selection.record(.focus(x: 0.2, y: 0.3))
        // Even if the physical lens subsequently reports locked, no manual selection was made.
        snapshot.manualFocus = selection.isManual
        #expect(try snapshot.validated(.focus(x: 0.8, y: 0.7)) == .focus(x: 0.8, y: 0.7))
        selection.record(.manualFocus(0.5))
        snapshot.manualFocus = selection.isManual
        #expect(throws: CameraControlError.unsupported) { try snapshot.validated(.focus(x: 0.5, y: 0.5)) }
        selection.record(.automaticFocus)
        snapshot.manualFocus = selection.isManual
        #expect(try snapshot.validated(.focus(x: 0.5, y: 0.5)) == .focus(x: 0.5, y: 0.5))
        selection.record(.manualFocus(0.4))
        selection.record(.reset)
        #expect(!selection.isManual)
    }

    @Test func zoomPresetsRespectActualDeviceRange() {
        #expect(CameraZoomPresets.values(in: 1...1) == [1])
        #expect(CameraZoomPresets.values(in: 1...2.5) == [1, 2])
        #expect(CameraZoomPresets.values(in: 1...10) == [1, 2, 3, 5])
        #expect(CameraZoomPresets.values(in: 1.2...1.8) == [1.2])
        #expect(CameraZoomPresets.values(in: 0...10).isEmpty)
    }

    @Test func hiddenReferenceIgnoresMovementAndMagnification() {
        let model = PilgrimageCameraViewModel(camera: ControlledCamera())
        model.moveReference(by: CGSize(width: 10, height: -4))
        model.scaleReference(by: 2)
        model.showsReference = false
        model.moveReference(by: CGSize(width: 100, height: 100))
        model.scaleReference(by: 3)
        model.showsReference = true
        #expect(model.offset == CGSize(width: 10, height: -4) && model.scale == 2)
        model.moveReference(by: CGSize(width: CGFloat.nan, height: 1))
        model.scaleReference(by: .infinity)
        #expect(model.offset == CGSize(width: 10, height: -4) && model.scale == 2)
        model.scaleReference(by: 10)
        #expect(model.scale == 4)
    }

    @Test func interruptionInvalidatesPendingCaptureAndKeepsRetryMessage() async throws {
        let camera = ControlledCamera()
        let model = PilgrimageCameraViewModel(camera: camera)
        await model.start()
        let capture = Task { await model.capture() }
        for _ in 0..<1000 {
            if camera.captureContinuation != nil { break }
            await Task.yield()
        }
        _ = try #require(camera.captureContinuation)
        camera.onInterruption?()
        #expect(!model.isReady && !model.isBusy && model.errorMessage == PilgrimageCameraError.interrupted.localizedDescription)
        camera.finishCapture(.success(Data([1])))
        await capture.value
        #expect(model.photoData == nil && model.errorMessage == PilgrimageCameraError.interrupted.localizedDescription)
        await model.start()
        #expect(model.isReady && model.errorMessage == nil)
        model.stop()
    }

    @Test(arguments: [false, true])
    func cameraMigrationSnapshotsReopenAndCascade(deletePlan: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Camera.store")
        let oldPhoto = Data(repeating: 7, count: 300_000)
        var oldID: UUID!
        do {
            let schema = Schema(versionedSchema: BeforeCameraSchema.self)
            let store = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(store)
            let plan = BeforeCameraSchema.PilgrimagePlan(animeTitle: "Trip", destination: "Tokyo", date: .now)
            let spot = BeforeCameraSchema.PilgrimageSpot(name: "Station", address: "Tokyo", latitude: 35, longitude: 139)
            spot.photoData = oldPhoto
            spot.sourceAnimeTitle = "Original Anime"
            spot.isVisited = true
            let log = BeforeCameraSchema.VisitLog(date: .now, notes: "Original log", spot: spot)
            oldID = log.id
            spot.visitLogs = [log]
            plan.spots = [spot]
            context.insert(plan)
            try context.save()
        }
        let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])
        let reference = Data(repeating: 31, count: 300_000)
        let visit = Data(repeating: 64, count: 310_000)
        do {
            let store = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
            let context = ModelContext(store)
            let plan = try #require(context.fetch(FetchDescriptor<PilgrimagePlan>()).first)
            let spot = try #require(plan.spots.first)
            let oldLog = try #require(spot.visitLogs.first)
            #expect(oldLog.id == oldID && oldLog.notes == "Original log")
            #expect(oldLog.photoData == nil && oldLog.referencePhotoData == nil && oldLog.sourceAnimeTitleSnapshot == nil)
            #expect(spot.photoData == oldPhoto && spot.referencePhotoData == nil && spot.isVisited)
            var draft = SpotDraft(name: spot.name, address: spot.address,
                                  coordinate: SpotCoordinate(latitude: 35, longitude: 139),
                                  isFavorite: false, isVisited: true, photoData: oldPhoto, referencePhotoData: reference)
            try SpotSaveService().update(spot, with: draft, in: context)
            let snapshot = VisitPhotoDraft(photoData: visit, referencePhotoData: spot.referencePhotoData,
                                           sourceAnimeTitle: spot.sourceAnimeTitle)
            try VisitLogSaveService().save(for: spot, date: .now, notes: "Photo visit", in: context, photo: snapshot)
            // Replacing the live reference/title must never update existing record snapshots.
            draft.referencePhotoData = Data([99])
            try SpotSaveService().update(spot, with: draft, in: context)
            spot.sourceAnimeTitle = "New Anime"
            try VisitLogSaveService().save(for: spot, date: .now, notes: "Text revisit", in: context)
            #expect(plan.spots.filter(\.isVisited).count == 1 && spot.visitLogs.count == 3)
            let survivor = PilgrimagePlan(animeTitle: "Keep", destination: "Kyoto", date: .now)
            survivor.spots = [PilgrimageSpot(name: "Keep", address: "Kyoto", latitude: 34, longitude: 135)]
            context.insert(survivor)
            try context.save()
        }
        do {
            let store = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
            let context = ModelContext(store)
            let plan = try #require(context.fetch(FetchDescriptor<PilgrimagePlan>()).first { $0.animeTitle == "Trip" })
            let spot = try #require(plan.spots.first)
            let log = try #require(spot.visitLogs.first { $0.notes == "Photo visit" })
            #expect(log.photoData == visit && log.referencePhotoData == reference)
            #expect(log.sourceAnimeTitleSnapshot == "Original Anime")
            #expect(spot.photoData == oldPhoto && spot.referencePhotoData == Data([99]))
            if deletePlan { try PilgrimageDeleteService().delete(plan, in: context) }
            else { try PilgrimageDeleteService().delete(spot, from: plan, in: context) }
        }
        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))
        let reader = ModelContext(reopened)
        #expect(try reader.fetchCount(FetchDescriptor<VisitLog>()) == 0)
        #expect(try reader.fetchCount(FetchDescriptor<PilgrimageSpot>()) == 1)
        #expect(try reader.fetchCount(FetchDescriptor<PilgrimagePlan>()) == (deletePlan ? 1 : 2))
    }

    @Test func referenceSaveFailureRestoresExistingPhotoAndUnrelatedEdits() throws {
        enum Failure: Error { case simulated }
        let store = try ModelContainer(for: PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(store)
        context.autosaveEnabled = false
        let plan = PilgrimagePlan(animeTitle: "Trip", destination: "Tokyo", date: .now)
        context.insert(plan)
        let original = SpotDraft(name: "Place", address: "Tokyo", coordinate: SpotCoordinate(latitude: 35, longitude: 139),
                                 isFavorite: false, isVisited: false, photoData: Data([1]), referencePhotoData: Data([2]))
        let failing = SpotSaveService(persist: { _ in throw Failure.simulated })
        #expect(throws: Failure.self) { try failing.add(original, to: plan, in: context) }
        #expect(plan.spots.isEmpty)
        try SpotSaveService().add(original, to: plan, in: context)
        let spot = try #require(plan.spots.first)
        plan.note = "Unrelated pending edit"
        var replacement = original
        replacement.referencePhotoData = Data([3])
        #expect(throws: Failure.self) { try failing.update(spot, with: replacement, in: context) }
        #expect(spot.referencePhotoData == Data([2]) && spot.photoData == Data([1]))
        #expect(plan.note == "Unrelated pending edit")
        try SpotSaveService().update(spot, with: replacement, in: context)
        replacement.referencePhotoData = nil
        #expect(throws: Failure.self) { try failing.update(spot, with: replacement, in: context) }
        #expect(spot.referencePhotoData == Data([3]))
        try SpotSaveService().update(spot, with: replacement, in: context)
        let loaded = try #require(ModelContext(store).fetch(FetchDescriptor<PilgrimageSpot>()).first)
        #expect(loaded.referencePhotoData == nil && loaded.photoData == Data([1]))
    }

    @Test func comparisonPreservesRatiosAndReferenceAboveVisit() throws {
        let layout = try VisitComparisonService.layout(reference: CGSize(width: 400, height: 200),
                                                       visit: CGSize(width: 200, height: 400), metadataHeight: 100)
        #expect(layout.reference == CGRect(x: 0, y: 0, width: 1200, height: 600))
        #expect(layout.visit == CGRect(x: 0, y: 600, width: 1200, height: 2400))
        #expect(layout.metadata.minY > layout.visit.maxY)
        #expect(layout.size.width == 1200 && layout.size.height > layout.metadata.maxY)
        let red = try solidPhoto(width: 400, height: 200, red: 1, blue: 0)
        let blue = try solidPhoto(width: 200, height: 400, red: 0, blue: 1)
        let data = try VisitComparisonService.jpeg(referenceData: red, photoData: blue,
                                                   spotName: "駅 Station", date: Date(timeIntervalSince1970: 0), workTitle: "Anime")
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 1200 && image.height > 3000)
        // Sample the encoded artifact to catch inverted vertical order, not only layout math.
        let top = try pixel(image, x: 600, y: 300)
        let bottom = try pixel(image, x: 600, y: 1800)
        #expect(top[0] > 200 && top[2] < 50)
        #expect(bottom[2] > 200 && bottom[0] < 50)
        let url = try VisitComparisonService.writeTemporaryJPEG(data)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try Data(contentsOf: url) == data && url.pathExtension == "jpg")
    }

    @Test func comparisonRejectsMissingUnreadableAndUnsafeDimensions() throws {
        #expect(throws: VisitComparisonService.Failure.self) {
            try VisitComparisonService.jpeg(referenceData: nil, photoData: Data(), spotName: "Place", date: .now, workTitle: nil)
        }
        #expect(throws: (any Error).self) {
            try VisitComparisonService.jpeg(referenceData: Data([0]), photoData: Data([0]), spotName: "Place", date: .now, workTitle: nil)
        }
        #expect(throws: VisitComparisonService.Failure.self) {
            try VisitComparisonService.layout(reference: .zero, visit: CGSize(width: 1, height: 1), metadataHeight: 0)
        }
        #expect(throws: VisitComparisonService.Failure.self) {
            try VisitComparisonService.layout(reference: CGSize(width: 1, height: 100_000), visit: CGSize(width: 1, height: 1), metadataHeight: 0)
        }
    }

    private func solidPhoto(width: Int, height: Int, red: CGFloat, blue: CGFloat) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: red, green: 0, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) throws -> [UInt8] {
        let crop = try #require(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        let context = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: bytes, count: 4))
    }
}

@MainActor
private final class ControlledCamera: PilgrimageCameraCapturing {
    var onInterruption: (@MainActor @Sendable () -> Void)?
    var onZoomChanged: (@MainActor @Sendable (Double) -> Void)?
    var accessError: PilgrimageCameraError?
    var captureContinuation: CheckedContinuation<Data, Error>?
    var starts = 0
    var stops = 0
    var zoomChanges: [(Double, Bool)] = []
    var holdsZoom = false
    var zoomError: Error?
    var zoomContinuation: CheckedContinuation<Void, Error>?
    func setZoom(_ value: Double, animated: Bool) async throws {
        let callback = onZoomChanged
        zoomChanges.append((value, animated))
        if holdsZoom { try await withCheckedThrowingContinuation { zoomContinuation = $0 } }
        if let zoomError { throw zoomError }
        controls.zoom = value
        callback?(value)
    }
    var controls = CameraControlSnapshot(zoomRange: 1...5, exposureRange: -2...2, flashModes: [.off, .auto, .on], supportsPointFocus: true)
    var adjustmentError: Error?
    var appliedChanges: [CameraControlChange] = []
    var holdsAdjustment = false
    var adjustmentContinuation: CheckedContinuation<CameraControlSnapshot, Error>?
    func controlSnapshot() async throws -> CameraControlSnapshot { controls }
    func apply(_ change: CameraControlChange) async throws -> CameraControlSnapshot {
        if let adjustmentError { throw adjustmentError }
        appliedChanges.append(change)
        if holdsAdjustment {
            return try await withCheckedThrowingContinuation { adjustmentContinuation = $0 }
        }
        switch change {
        case .zoom(let value): controls.zoom = value
        case .exposure(let value): controls.exposureBias = value
        case .flash(let mode): controls.flash = mode
        case .focus: break
        case .reset:
            controls.zoom = 1; controls.exposureBias = 0; controls.flash = .off
            controls.manualExposure = false; controls.manualWhiteBalance = false; controls.manualFocus = false
        case .lockExposure: controls.manualExposure = true
        case .automaticExposure: controls.manualExposure = false
        case .manualExposure(let iso, let duration): controls.iso = iso; controls.duration = duration
        case .whiteBalance(let temperature, let tint):
            controls.manualWhiteBalance = true; controls.temperature = temperature; controls.tint = tint
        case .automaticWhiteBalance: controls.manualWhiteBalance = false
        case .manualFocus(let value): controls.manualFocus = true; controls.lensPosition = value
        case .automaticFocus: controls.manualFocus = false
        }
        return controls
    }
    func finishAdjustment(_ result: Result<CameraControlSnapshot, Error>) {
        let continuation = adjustmentContinuation
        adjustmentContinuation = nil
        continuation?.resume(with: result)
    }
    func requestAccess() async throws { if let accessError { throw accessError } }
    func start() async throws { starts += 1 }
    func stop() { stops += 1 }
    func capture(rotationAngle: CGFloat) async throws -> Data {
        try await withCheckedThrowingContinuation { captureContinuation = $0 }
    }
    func finishCapture(_ result: Result<Data, Error>) {
        let continuation = captureContinuation
        captureContinuation = nil
        continuation?.resume(with: result)
    }
}

extension SpotPhotoTests {
    @Test func interactiveZoomCoalescesTargetsAndPreventsEarlyCapture() async throws {
        let camera = ControlledCamera()
        let model = PilgrimageCameraViewModel(camera: camera)
        await model.start()
        camera.holdsZoom = true
        model.requestZoom(2, animated: false)
        for _ in 0..<1000 { if camera.zoomContinuation != nil { break }; await Task.yield() }
        let continuation = try #require(camera.zoomContinuation)
        model.requestZoom(3, animated: false)
        model.requestZoom(4, animated: false)
        await model.capture()
        #expect(camera.captureContinuation == nil && model.isZoomRequestPending)
        camera.holdsZoom = false
        camera.zoomContinuation = nil
        continuation.resume()
        for _ in 0..<1000 { if !model.isZoomRequestPending { break }; await Task.yield() }
        #expect(camera.zoomChanges.count == 2)
        #expect(camera.zoomChanges.last?.0 == 4 && camera.zoomChanges.last?.1 == false)
        #expect(model.controls?.zoom == 4 && !model.isZoomRequestPending)
        model.requestZoom(2, animated: true)
        for _ in 0..<1000 { if !model.isZoomRequestPending { break }; await Task.yield() }
        #expect(camera.zoomChanges.last?.0 == 2 && camera.zoomChanges.last?.1 == true)
        #expect(model.controls?.zoom == 2)
        model.stop()
    }

    @Test func oldZoomCallbacksCannotUpdateRestartedSession() async throws {
        let camera = ControlledCamera()
        let model = PilgrimageCameraViewModel(camera: camera)
        await model.start()
        camera.holdsZoom = true
        model.requestZoom(3, animated: false)
        for _ in 0..<1000 { if camera.zoomContinuation != nil { break }; await Task.yield() }
        let continuation = try #require(camera.zoomContinuation)
        model.stop()
        await model.start()
        camera.zoomContinuation = nil
        continuation.resume()
        for _ in 0..<30 { await Task.yield() }
        #expect(model.isReady && !model.isZoomRequestPending && model.controls?.zoom == 1)
        model.stop()
    }

    @Test func failedZoomAllowsRetryAndLeavesCameraReady() async {
        let camera = ControlledCamera()
        let model = PilgrimageCameraViewModel(camera: camera)
        await model.start()
        camera.zoomError = PilgrimageCameraError.interrupted
        model.requestZoom(2, animated: false)
        for _ in 0..<1000 { if !model.isZoomRequestPending { break }; await Task.yield() }
        #expect(model.controlError != nil && model.isReady && model.controls?.zoom == 1)
        camera.zoomError = nil
        model.requestZoom(3, animated: false)
        for _ in 0..<1000 { if !model.isZoomRequestPending { break }; await Task.yield() }
        #expect(model.controlError == nil && model.controls?.zoom == 3)
        model.stop()
    }

    @Test func cameraControlsValidateCapabilitiesRangesAndModes() throws {
        var controls = CameraControlSnapshot(zoomRange: 1...5, exposureRange: -2...2, flashModes: [.off, .auto], supportsPointFocus: true)
        #expect(try controls.validated(.zoom(1)) == .zoom(1))
        #expect(try controls.validated(.zoom(5)) == .zoom(5))
        #expect(try controls.validated(.exposure(-2)) == .exposure(-2))
        #expect(try controls.validated(.focus(x: 0, y: 1)) == .focus(x: 0, y: 1))
        for value in [0, 6, .nan, .infinity] {
            #expect(throws: CameraControlError.outOfRange) { try controls.validated(.zoom(value)) }
        }
        #expect(throws: CameraControlError.unsupported) { try controls.validated(.flash(.on)) }
        #expect(throws: CameraControlError.outOfRange) { try controls.validated(.focus(x: -0.1, y: 0.5)) }
        #expect(throws: CameraControlError.outOfRange) { try controls.validated(.focus(x: .nan, y: 0.5)) }
        #expect(throws: CameraControlError.unsupported) { try controls.validated(.lockExposure) }
        #expect(throws: CameraControlError.unsupported) { try controls.validated(.whiteBalance(temperature: 5000, tint: 0)) }
        #expect(throws: CameraControlError.unsupported) { try controls.validated(.manualFocus(0.5)) }
        controls.supportsManualExposure = true
        controls.isoRange = 50...1600
        controls.durationRange = 0.001...1
        #expect(throws: CameraControlError.unsupported) { try controls.validated(.manualExposure(iso: 100, duration: 0.01)) }
        controls.manualExposure = true
        #expect(try controls.validated(.manualExposure(iso: 1600, duration: 0.001)) == .manualExposure(iso: 1600, duration: 0.001))
        #expect(throws: CameraControlError.outOfRange) { try controls.validated(.manualExposure(iso: .nan, duration: 0.01)) }
        #expect(throws: CameraControlError.outOfRange) { try controls.validated(.manualExposure(iso: 100, duration: 0)) }
        #expect(throws: CameraControlError.outOfRange) { try controls.validated(.manualExposure(iso: 100, duration: 2)) }
        #expect(throws: CameraControlError.unsupported) { try controls.validated(.exposure(0)) }
        controls.supportsManualFocus = true
        controls.manualFocus = true
        #expect(try controls.validated(.manualFocus(1)) == .manualFocus(1))
        #expect(throws: CameraControlError.unsupported) { try controls.validated(.focus(x: 0.5, y: 0.5)) }
        #expect(throws: CameraControlError.outOfRange) { try controls.validated(.manualFocus(.infinity)) }
        controls.supportsManualWhiteBalance = true
        #expect(try controls.validated(.whiteBalance(temperature: 2000, tint: -150)) == .whiteBalance(temperature: 2000, tint: -150))
        #expect(throws: CameraControlError.outOfRange) { try controls.validated(.whiteBalance(temperature: 10001, tint: 0)) }
        #expect(throws: CameraControlError.outOfRange) { try controls.validated(.whiteBalance(temperature: 5000, tint: .nan)) }
        let gains = CameraControlSnapshot.whiteBalanceGains(red: -1, green: 2, blue: 50, maximum: 4)
        #expect(gains.red == 1 && gains.green == 2 && gains.blue == 4)
        let invalidGains = CameraControlSnapshot.whiteBalanceGains(red: .nan, green: .infinity, blue: 2, maximum: .nan)
        #expect(invalidGains.red == 1 && invalidGains.green == 1 && invalidGains.blue == 1)
    }

    @Test func cameraControlFailureRetryAndResetPreserveReferenceAlignment() async throws {
        let camera = ControlledCamera()
        camera.controls.supportsManualExposure = true
        camera.controls.supportsManualWhiteBalance = true
        camera.controls.supportsManualFocus = true
        camera.controls.isoRange = 50...1600
        camera.controls.durationRange = 0.001...1
        let model = PilgrimageCameraViewModel(camera: camera)
        await model.start()
        #expect(model.isReady && model.controls?.zoom == 1)
        await model.adjustCamera(.zoom(3))
        #expect(model.controls?.zoom == 3 && model.controlError == nil)
        camera.adjustmentError = PilgrimageCameraError.interrupted
        await model.adjustCamera(.exposure(1))
        #expect(model.controlError != nil && model.isReady && !model.isAdjustingCamera && model.controls?.exposureBias == 0)
        camera.adjustmentError = nil
        await model.adjustCamera(.exposure(1))
        #expect(model.controlError == nil && model.controls?.exposureBias == 1)
        await model.adjustCamera(.lockExposure)
        await model.adjustCamera(.manualExposure(iso: 400, duration: 0.01))
        await model.adjustCamera(.whiteBalance(temperature: 6000, tint: 10))
        await model.adjustCamera(.manualFocus(0.2))
        #expect(model.controls?.manualExposure == true && model.controls?.iso == 400 && model.controls?.duration == 0.01)
        #expect(model.controls?.manualWhiteBalance == true && model.controls?.manualFocus == true)
        model.scale = 2
        model.offset = CGSize(width: 10, height: 20)
        model.opacity = 0.7
        await model.adjustCamera(.reset)
        #expect(model.controls?.zoom == 1 && model.controls?.exposureBias == 0 && model.controls?.flash == .off)
        #expect(model.controls?.manualExposure == false && model.controls?.manualWhiteBalance == false && model.controls?.manualFocus == false)
        #expect(model.scale == 2 && model.offset == CGSize(width: 10, height: 20) && model.opacity == 0.7)
        let count = camera.appliedChanges.count
        await model.adjustCamera(.zoom(.nan))
        #expect(model.controlError != nil && camera.appliedChanges.count == count)
        model.stop()
    }

    @Test(arguments: [false, true])
    func cameraAdjustmentBlocksCaptureAndIgnoresOldCompletion(fails: Bool) async throws {
        let camera = ControlledCamera()
        let model = PilgrimageCameraViewModel(camera: camera)
        await model.start()
        camera.holdsAdjustment = true
        let request = Task { await model.adjustCamera(.zoom(3)) }
        for _ in 0..<100 {
            if camera.adjustmentContinuation != nil { break }
            await Task.yield()
        }
        _ = try #require(camera.adjustmentContinuation)
        #expect(model.isAdjustingCamera)
        await model.capture()
        #expect(camera.captureContinuation == nil)
        await model.adjustCamera(.exposure(1))
        #expect(camera.appliedChanges.count == 1)
        model.stop()
        await model.start()
        var old = camera.controls
        old.zoom = 3
        camera.finishAdjustment(fails ? .failure(PilgrimageCameraError.interrupted) : .success(old))
        await request.value
        #expect(model.isReady && !model.isAdjustingCamera && model.controls?.zoom == 1 && model.controlError == nil)
        model.stop()
    }

    @Test(arguments: [-1.0, 0.0, 0.75, 2.0, Double.nan])
    func cameraReferencePreferencesInitializeAndReset(opacity: Double) {
        let model = PilgrimageCameraViewModel(camera: ControlledCamera(), defaultOpacity: opacity, defaultShowsReference: false)
        let expected = opacity.isFinite ? min(1, max(0, opacity)) : 0.5
        #expect(model.opacity == expected && !model.showsReference)
        model.opacity = 0.1
        model.showsReference = true
        model.scale = 2
        model.offset = CGSize(width: 5, height: 7)
        model.resetReference()
        #expect(model.opacity == expected && !model.showsReference && model.scale == 1 && model.offset == .zero)
    }

    @Test func cameraDenialRetryAndReferenceReset() async {
        let camera = ControlledCamera()
        let model = PilgrimageCameraViewModel(camera: camera)
        camera.accessError = .denied
        await model.start()
        #expect(model.permissionDenied && !model.isReady && model.errorMessage != nil)
        #expect(camera.starts == 0)
        camera.accessError = nil
        await model.start()
        #expect(model.isReady && !model.permissionDenied && model.errorMessage == nil)
        model.opacity = 0; model.showsReference = false; model.scale = 3
        model.offset = CGSize(width: 40, height: -80)
        model.resetReference()
        #expect(model.opacity == 0.5 && model.showsReference && model.scale == 1 && model.offset == .zero)
        model.stop()
        #expect(!model.isReady && !model.isBusy)
    }

    @Test func cameraLateCaptureCannotReplaceNewSessionOrReview() async throws {
        let camera = ControlledCamera()
        let model = PilgrimageCameraViewModel(camera: camera)
        await model.start()
        let oldCapture = Task { await model.capture() }
        for _ in 0..<1000 {
            if camera.captureContinuation != nil { break }
            await Task.yield()
        }
        _ = try #require(camera.captureContinuation)
        #expect(model.isBusy)
        model.stop() // Background or dismissal invalidates the pending UI result.
        await model.start()
        camera.finishCapture(.success(Data([1])))
        await oldCapture.value
        #expect(model.photoData == nil && model.isReady && !model.isBusy)
        let capture = Task { await model.capture() }
        for _ in 0..<1000 {
            if camera.captureContinuation != nil { break }
            await Task.yield()
        }
        _ = try #require(camera.captureContinuation)
        camera.finishCapture(.success(Data([2])))
        await capture.value
        #expect(model.photoData == Data([2]) && !model.isReady && !model.isBusy)
        let startCount = camera.starts
        await model.start() // Returning from background during review must not start the camera.
        #expect(model.photoData == Data([2]) && camera.starts == startCount)
    }

    @Test func cameraCaptureFailureRetainsReadyStateForRetry() async throws {
        let camera = ControlledCamera()
        let model = PilgrimageCameraViewModel(camera: camera)
        await model.start()
        let capture = Task { await model.capture() }
        for _ in 0..<1000 {
            if camera.captureContinuation != nil { break }
            await Task.yield()
        }
        _ = try #require(camera.captureContinuation)
        camera.finishCapture(.failure(PilgrimageCameraError.captureFailed))
        await capture.value
        #expect(model.isReady && !model.isBusy && model.photoData == nil && model.errorMessage != nil)
        model.stop()
    }
}
