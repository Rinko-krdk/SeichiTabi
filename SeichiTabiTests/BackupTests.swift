import CoreLocation
import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct BackupTests {
    private enum Failure: Error { case simulated }
    private let schema = Schema([Guide.self, GuidePlace.self, SavedPlace.self, VisitLog.self])

    private func memoryStore() throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func fixture(in context: ModelContext) throws -> (guideA: Guide, guideB: Guide, shared: SavedPlace, custom: SavedPlace) {
        let service = SavedPlaceService()
        let shared = try service.create(
            PlaceDraft(name: "Station", address: "Tokyo",
                       coordinate: .init(latitude: 35.7, longitude: 139.7),
                       note: "Meet here", isFavorite: true, photoData: Data(repeating: 7, count: 100_000)),
            in: context
        )
        shared.anitabiBangumiID = 22759
        shared.anitabiPointID = "p1"
        shared.sourceAnimeTitle = "Work"
        let custom = try service.create(
            PlaceDraft(name: "Cafe", address: "Toyama",
                       coordinate: .init(latitude: 36.7, longitude: 137.2),
                       note: "", isFavorite: false, photoData: nil),
            in: context
        )
        for date in [Date(timeIntervalSince1970: 1_700_000_000), Date(timeIntervalSince1970: 1_800_000_000)] {
            let visit = VisitLog(date: date, place: shared)
            context.insert(visit)
            shared.visitLogs.append(visit)
        }

        let guideA = try GuideService().create(name: "A", note: "First", in: context)
        let guideB = try GuideService().create(name: "B", in: context)
        try GuideService().add(shared, to: guideA, in: context)
        try GuideService().add(custom, to: guideA, in: context)
        try GuideService().add(shared, to: guideB, in: context)
        try context.save()
        return (guideA, guideB, shared, custom)
    }

    @Test func roundTripPreservesGuidesPlacesFavoritesNotesPhotosAndVisits() throws {
        let source = try memoryStore()
        let sourceContext = ModelContext(source)
        let original = try fixture(in: sourceContext)
        let service = BackupService()
        let archive = try service.decode(service.export(from: sourceContext))
        #expect(archive.format == SeichiTabiBackup.formatName)
        #expect(archive.version == SeichiTabiBackup.currentVersion)
        #expect(archive.guides.count == 2 && archive.placeCount == 2 && archive.visitCount == 2)

        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Restored.store")
        let target = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let result = try service.restore(archive, into: target)
        #expect(result.addedGuides == 2 && result.addedPlaces == 2 && result.skippedGuides == 0)

        let duplicate = try service.restore(archive, into: target)
        #expect(duplicate.addedGuides == 0 && duplicate.skippedGuides == 2 && duplicate.addedPlaces == 0)

        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let reader = ModelContext(reopened)
        #expect(try reader.fetchCount(FetchDescriptor<Guide>()) == 2)
        #expect(try reader.fetchCount(FetchDescriptor<SavedPlace>()) == 2)
        #expect(try reader.fetchCount(FetchDescriptor<GuidePlace>()) == 3)
        #expect(try reader.fetchCount(FetchDescriptor<VisitLog>()) == 2)

        let places = try reader.fetch(FetchDescriptor<SavedPlace>())
        let shared = try #require(places.first { $0.id == original.shared.id })
        #expect(shared.name == "Station" && shared.note == "Meet here" && shared.isFavorite)
        #expect(shared.photoData == Data(repeating: 7, count: 100_000))
        #expect(shared.visitLogs.count == 2)
        #expect(shared.guideEntries.count == 2)
        let guideA = try #require(try reader.fetch(FetchDescriptor<Guide>()).first { $0.id == original.guideA.id })
        #expect(guideA.orderedPlaces.map(\.name) == ["Station", "Cafe"])
    }

    @Test func verifiedCheckInDaySurvivesBackupRestore() throws {
        let source = try memoryStore()
        let context = ModelContext(source)
        let place = try SavedPlaceService().create(
            PlaceDraft(name: "Spot", address: "", coordinate: .init(latitude: 35, longitude: 139),
                       note: "", isFavorite: false, photoData: nil), in: context
        )
        let now = try #require(ISO8601DateFormatter().date(from: "2026-12-14T14:30:00Z"))
        let location = CLLocation(coordinate: CLLocationCoordinate2D(latitude: 35, longitude: 139),
                                  altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5,
                                  timestamp: now)
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        try SavedPlaceService().checkIn(to: place, location: location, at: now, timeZone: tokyo, in: context)

        let backup = try BackupService().decode(BackupService().export(from: context))
        #expect(backup.visits.first?.localDayID == "2026-12-14")
        let target = try memoryStore()
        _ = try BackupService().restore(backup, into: target)
        let reader = ModelContext(target)
        let restored = try #require(try reader.fetch(FetchDescriptor<VisitLog>()).first)
        #expect(restored.localDayID == "2026-12-14")
        #expect(restored.date == now)
    }

    @Test func invalidArchivesAreRejectedWithoutMutation() throws {
        let service = BackupService()
        var archive = SeichiTabiBackup(guides: [], places: [], visits: [])
        let place = SeichiTabiBackup.PlaceRecord(
            id: UUID(), name: "Place", address: "", latitude: .nan, longitude: 139,
            note: nil, createdAt: .now, isFavorite: false, imageURL: nil, photoData: nil,
            anitabiBangumiID: nil, anitabiPointID: nil, sourceAnimeTitle: nil,
            anitabiOrigin: nil, anitabiOriginURL: nil
        )
        archive.places = [place]
        let encoder = JSONEncoder()
        encoder.nonConformingFloatEncodingStrategy = .convertToString(
            positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN"
        )
        let data = try encoder.encode(archive)
        #expect(throws: BackupError.nonfiniteCoordinates) { try service.decode(data) }

        archive.places[0].latitude = 35
        archive.guides = [.init(id: UUID(), name: "Guide", note: nil, createdAt: .now,
                                entries: [.init(placeID: UUID(), position: 0, addedAt: .now)])]
        let missingReference = try JSONEncoder().encode(archive)
        #expect(throws: BackupError.invalidContents) { try service.decode(missingReference) }

        archive.guides[0].entries[0].placeID = place.id
        archive.visits = [.init(id: UUID(), date: .now, placeID: UUID())]
        let missingVisitPlace = try JSONEncoder().encode(archive)
        #expect(throws: BackupError.invalidContents) { try service.decode(missingVisitPlace) }
    }

    @Test func failedRestoreLeavesExistingDataUntouched() throws {
        let container = try memoryStore()
        let context = ModelContext(container)
        _ = try fixture(in: context)
        let archive = try BackupService().decode(BackupService().export(from: context))
        let beforeGuides = try context.fetchCount(FetchDescriptor<Guide>())
        let beforePlaces = try context.fetchCount(FetchDescriptor<SavedPlace>())
        let failing = BackupService(persist: { _ in throw Failure.simulated })
        #expect(throws: Failure.self) { try failing.restore(archive, into: container) }
        #expect(try context.fetchCount(FetchDescriptor<Guide>()) == beforeGuides)
        #expect(try context.fetchCount(FetchDescriptor<SavedPlace>()) == beforePlaces)
    }

    @Test func unsupportedAndDuplicateContentIsRejected() throws {
        let service = BackupService()
        var archive = SeichiTabiBackup(guides: [], places: [], visits: [])
        archive.version = 99
        #expect(throws: BackupError.unsupportedFormat) {
            try service.decode(JSONEncoder().encode(archive))
        }

        archive.version = SeichiTabiBackup.currentVersion
        let place = SeichiTabiBackup.PlaceRecord(
            id: UUID(), name: "Place", address: "", latitude: 35, longitude: 139,
            note: nil, createdAt: .now, isFavorite: false, imageURL: nil, photoData: nil,
            anitabiBangumiID: 1, anitabiPointID: "p", sourceAnimeTitle: nil,
            anitabiOrigin: nil, anitabiOriginURL: nil
        )
        archive.places = [place, place]
        #expect(throws: BackupError.invalidContents) {
            try service.decode(JSONEncoder().encode(archive))
        }
    }

    @Test func interruptedLegacyBackupRetriesWithACompleteSnapshot() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = root.appending(path: "default.store")
        let wal = root.appending(path: "default.store-wal")
        let support = root.appending(path: "default.store_support", directoryHint: .isDirectory)
        let backup = root.appending(path: "LegacyStoreBackup", directoryHint: .isDirectory)
        try Data("database".utf8).write(to: legacy)
        try Data("journal".utf8).write(to: wal)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try Data("photo".utf8).write(to: support.appending(path: "blob"))

        var copies = 0
        #expect(throws: Failure.self) {
            try AppStore.backupLegacyStoreIfNeeded(legacyStore: legacy, backupDirectory: backup) { source, destination in
                copies += 1
                if copies == 2 { throw Failure.simulated }
                try FileManager.default.copyItem(at: source, to: destination)
            }
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: backup.path)
            .filter { $0.hasPrefix("snapshot-") }.isEmpty)

        try AppStore.backupLegacyStoreIfNeeded(legacyStore: legacy, backupDirectory: backup)
        let snapshots = try FileManager.default.contentsOfDirectory(atPath: backup.path)
            .filter { $0.hasPrefix("snapshot-") }
        #expect(snapshots.count == 1)
        let snapshot = backup.appending(path: try #require(snapshots.first))
        #expect(try Data(contentsOf: snapshot.appending(path: "default.store")) == Data("database".utf8))
        #expect(try Data(contentsOf: snapshot.appending(path: "default.store-wal")) == Data("journal".utf8))
        #expect(try Data(contentsOf: snapshot.appending(path: "default.store_support/blob")) == Data("photo".utf8))
        #expect(try Data(contentsOf: legacy) == Data("database".utf8))

        try AppStore.backupLegacyStoreIfNeeded(legacyStore: legacy, backupDirectory: backup) { _, _ in
            throw Failure.simulated
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: backup.path)
            .filter { $0.hasPrefix("snapshot-") }.count == 1)

        try Data("damaged".utf8).write(to: snapshot.appending(path: "default.store-wal"))
        try AppStore.backupLegacyStoreIfNeeded(legacyStore: legacy, backupDirectory: backup)
        #expect(try FileManager.default.contentsOfDirectory(atPath: backup.path)
            .filter { $0.hasPrefix("snapshot-") }.count == 2)
    }
}
