import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct VisitLogTests {
    private enum Failure: Error { case simulated }
    private let schema = Schema([Guide.self, GuidePlace.self, SavedPlace.self, VisitLog.self])

    private func place(in context: ModelContext) throws -> SavedPlace {
        try SavedPlaceService().create(
            PlaceDraft(name: "Place", address: "", coordinate: .init(latitude: 35, longitude: 139),
                       note: "", isFavorite: false, photoData: nil),
            in: context
        )
    }

    private func historicalVisit(to place: SavedPlace, date: Date, in context: ModelContext) throws {
        let visit = VisitLog(date: date, place: place)
        context.insert(visit)
        place.visitLogs.append(visit)
        try context.save()
    }

    @Test func visitsPersistAcrossReopenAndSupportBackdatedDates() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "Visits.store")
        let identifier: UUID
        do {
            let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
            let context = ModelContext(container)
            let place = try place(in: context)
            identifier = place.id
            try historicalVisit(to: place, date: Date(timeIntervalSince1970: 1_700_000_000), in: context)
            try historicalVisit(to: place, date: Date(timeIntervalSince1970: 1_800_000_000), in: context)
        }

        let reopened = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: url))
        let reader = ModelContext(reopened)
        let place = try #require(reader.fetch(FetchDescriptor<SavedPlace>()).first { $0.id == identifier })
        #expect(place.isVisited && place.visitLogs.count == 2)
        #expect(place.visitLogs.map(\.date).sorted() == [
            Date(timeIntervalSince1970: 1_700_000_000),
            Date(timeIntervalSince1970: 1_800_000_000)
        ])
        let log = try #require(place.visitLogs.first)
        try SavedPlaceService().deleteVisit(log, in: reader)
        #expect(place.isVisited && place.visitLogs.count == 1)
        try SavedPlaceService().deleteVisit(try #require(place.visitLogs.first), in: reader)
        #expect(!place.isVisited)
    }

    @Test func failedDeleteRestoresVisit() throws {
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let place = try place(in: context)
        try historicalVisit(to: place, date: .now, in: context)
        let log = try #require(place.visitLogs.first)
        let failing = SavedPlaceService(persist: { _ in throw Failure.simulated })
        #expect(throws: Failure.self) { try failing.deleteVisit(log, in: context) }
        #expect(place.isVisited && place.visitLogs.count == 1)
    }
}
