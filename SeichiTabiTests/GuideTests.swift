import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct GuideTests {
    private let schema = Schema([Guide.self, GuidePlace.self, SavedPlace.self, VisitLog.self])

    private func store() throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func place(_ name: String, in context: ModelContext) throws -> SavedPlace {
        try SavedPlaceService().create(
            PlaceDraft(name: name, address: "", coordinate: .init(latitude: 35, longitude: 139),
                       note: "", isFavorite: false, photoData: nil),
            in: context
        )
    }

    @Test func addIsIdempotentAndOrderCanChange() throws {
        let container = try store()
        let context = ModelContext(container)
        let first = try place("First", in: context)
        let second = try place("Second", in: context)
        let guide = try GuideService().create(name: "Guide", in: context)

        #expect(try GuideService().add(first, to: guide, in: context))
        #expect(try GuideService().add(second, to: guide, in: context))
        #expect(try GuideService().add(first, to: guide, in: context) == false)
        #expect(guide.entries.count == 2)
        #expect(guide.orderedPlaces.map(\.name) == ["First", "Second"])

        let entries = guide.entries.sorted { $0.position < $1.position }
        try GuideService().reorder(guide, entries: Array(entries.reversed()), in: context)
        #expect(guide.orderedPlaces.map(\.name) == ["Second", "First"])
        let reader = ModelContext(container)
        let reloaded = try #require(try reader.fetch(FetchDescriptor<Guide>()).first)
        #expect(reloaded.orderedPlaces.map(\.name) == ["Second", "First"])
    }

    @Test func emptyGuideNameIsRejected() throws {
        let context = ModelContext(try store())
        #expect(throws: GuideError.invalidName) {
            try GuideService().create(name: " \n", in: context)
        }
        #expect(try context.fetchCount(FetchDescriptor<Guide>()) == 0)
    }
}
