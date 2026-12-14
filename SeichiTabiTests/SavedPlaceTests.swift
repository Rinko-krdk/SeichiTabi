import CoreLocation
import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct SavedPlaceTests {
    private enum Failure: Error { case simulated }
    private let schema = Schema([Guide.self, GuidePlace.self, SavedPlace.self, VisitLog.self])

    private func store() throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func point(_ pointID: String = "p1", work: Int = 22759) throws -> AtlasPoint {
        AtlasPoint(id: try #require(AnitabiSourceKey(bangumiID: work, pointID: pointID)),
                   coordinate: SpotCoordinate(latitude: 35.7, longitude: 139.7), priority: 1)
    }

    private func historicalVisit(to place: SavedPlace, date: Date, in context: ModelContext) throws {
        let visit = VisitLog(date: date, place: place)
        context.insert(visit)
        place.visitLogs.append(visit)
        try context.save()
    }

    @Test func sameAtlasPointIsReusedAcrossGuidesAndFavorites() throws {
        let container = try store()
        let context = ModelContext(container)
        let service = SavedPlaceService()
        let point = try point()

        let first = try service.savedPlace(for: point, title: "Station", workTitle: "Work", in: context)
        let second = try service.savedPlace(for: point, title: "Station", workTitle: "Work", in: context)
        #expect(first === second)
        #expect(try context.fetchCount(FetchDescriptor<SavedPlace>()) == 1)

        let guideA = try GuideService().create(name: "A", in: context)
        let guideB = try GuideService().create(name: "B", in: context)
        #expect(try GuideService().add(first, to: guideA, in: context))
        #expect(try GuideService().add(first, to: guideB, in: context))
        #expect(try GuideService().add(first, to: guideA, in: context) == false)
        #expect(first.guideEntries.count == 2)

        try service.toggleFavorite(for: point, title: "Station", workTitle: "Work", in: context)
        #expect(first.isFavorite)
        try historicalVisit(to: first, date: .now, in: context)

        try GuideService().delete(guideA, in: context)
        let check = ModelContext(container)
        #expect(try check.fetchCount(FetchDescriptor<Guide>()) == 1)
        #expect(try check.fetchCount(FetchDescriptor<SavedPlace>()) == 1)
        let saved = try #require(try check.fetch(FetchDescriptor<SavedPlace>()).first)
        #expect(saved.isFavorite && saved.guideEntries.count == 1)
        #expect(saved.isVisited && saved.visitLogs.count == 1)
        #expect(try check.fetchCount(FetchDescriptor<VisitLog>()) == 1)
    }

    @Test func atlasSnapshotPersistsAndEnrichesExistingIdentity() throws {
        let container = try store()
        let context = ModelContext(container)
        let point = try point()
        let service = SavedPlaceService()
        let place = try service.savedPlace(for: point, title: "Station", workTitle: "Work", in: context)
        place.name = "My own name"
        try context.save()

        let snapshot = AtlasPlaceSnapshot(imageURL: URL(string: "https://example.com/scene.jpg"),
                                          origin: "Contributor", originURL: URL(string: "https://example.com/place"))
        let reused = try service.savedPlace(for: point, title: "Station", workTitle: "Work",
                                            snapshot: snapshot, in: context)
        #expect(reused === place)
        let reader = ModelContext(container)
        let saved = try #require(try reader.fetch(FetchDescriptor<SavedPlace>()).first)
        #expect(saved.name == "My own name")
        #expect(saved.imageURL == snapshot.imageURL?.absoluteString)
        #expect(saved.anitabiOrigin == "Contributor")
        #expect(saved.anitabiOriginURL == snapshot.originURL?.absoluteString)
        #expect(try reader.fetchCount(FetchDescriptor<SavedPlace>()) == 1)
    }

    @Test func atlasIdentityFetchFailureNeverCreatesAnotherPlace() throws {
        let container = try store()
        let context = ModelContext(container)
        let point = try point()
        let failing = SavedPlaceService(fetchPlaces: { _ in throw Failure.simulated })
        #expect(throws: Failure.self) {
            try failing.savedPlace(for: point, title: "Station", workTitle: "Work", in: context)
        }
        #expect(try context.fetchCount(FetchDescriptor<SavedPlace>()) == 0)
    }

    @Test func removingFromGuideKeepsPlacePhotoFavoriteAndVisits() throws {
        let container = try store()
        let context = ModelContext(container)
        let service = SavedPlaceService()
        let place = try service.create(
            PlaceDraft(name: "Place", address: "Tokyo", coordinate: .init(latitude: 35, longitude: 139),
                       note: "Note", isFavorite: true, photoData: Data([1, 2, 3])),
            in: context
        )
        let guide = try GuideService().create(name: "Guide", in: context)
        try GuideService().add(place, to: guide, in: context)
        try historicalVisit(to: place, date: .now, in: context)
        let entry = try #require(guide.entries.first)

        try GuideService().remove(entry, in: context)

        let check = ModelContext(container)
        let saved = try #require(try check.fetch(FetchDescriptor<SavedPlace>()).first)
        #expect(saved.name == "Place" && saved.note == "Note" && saved.isFavorite)
        #expect(saved.photoData == Data([1, 2, 3]) && saved.isVisited)
        #expect(saved.guideEntries.isEmpty)
        #expect(try check.fetchCount(FetchDescriptor<Guide>()) == 1)
    }

    @Test func visitedIsDerivedFromVisitLogs() throws {
        let container = try store()
        let context = ModelContext(container)
        let service = SavedPlaceService()
        let place = try service.create(
            PlaceDraft(name: "Place", address: "", coordinate: .init(latitude: 35, longitude: 139),
                       note: "", isFavorite: false, photoData: nil),
            in: context
        )
        let firstDate = Date(timeIntervalSince1970: 1_700_000_000)
        try historicalVisit(to: place, date: firstDate, in: context)
        #expect(place.isVisited && place.visitLogs.count == 1)

        let log = try #require(place.visitLogs.first)
        try service.deleteVisit(log, in: context)
        #expect(!place.isVisited && place.visitLogs.isEmpty)
    }

    @Test func failedVisitDoesNotMarkPlaceVisited() throws {
        let container = try store()
        let context = ModelContext(container)
        let place = try SavedPlaceService().create(
            PlaceDraft(name: "Place", address: "", coordinate: .init(latitude: 35, longitude: 139),
                       note: "", isFavorite: false, photoData: nil),
            in: context
        )
        let failing = SavedPlaceService(persist: { _ in throw Failure.simulated })
        let location = CLLocation(coordinate: CLLocationCoordinate2D(latitude: 35, longitude: 139),
                                  altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5,
                                  timestamp: .now)
        #expect(throws: Failure.self) {
            try failing.checkIn(to: place, location: location, in: context)
        }
        #expect(!place.isVisited && place.visitLogs.isEmpty)
    }

    @Test func deletingPlaceCascadesVisitsAndGuideEntries() throws {
        let container = try store()
        let context = ModelContext(container)
        let service = SavedPlaceService()
        let place = try service.create(
            PlaceDraft(name: "Place", address: "", coordinate: .init(latitude: 35, longitude: 139),
                       note: "", isFavorite: true, photoData: Data([1])),
            in: context
        )
        let guideA = try GuideService().create(name: "A", in: context)
        let guideB = try GuideService().create(name: "B", in: context)
        try GuideService().add(place, to: guideA, in: context)
        try GuideService().add(place, to: guideB, in: context)
        try historicalVisit(to: place, date: .now, in: context)

        try service.delete(place, in: context)

        let check = ModelContext(container)
        #expect(try check.fetchCount(FetchDescriptor<SavedPlace>()) == 0)
        #expect(try check.fetchCount(FetchDescriptor<VisitLog>()) == 0)
        #expect(try check.fetchCount(FetchDescriptor<GuidePlace>()) == 0)
        #expect(try check.fetchCount(FetchDescriptor<Guide>()) == 2)
    }

    @Test func photoUpdateFailureRestoresOriginal() throws {
        let container = try store()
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
