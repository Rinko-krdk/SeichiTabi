import Foundation
import SwiftData
import Testing
@testable import SeichiTabi

@MainActor
struct AnitabiDetailsTests {
    @Test func detailDecodingHandlesMixedEpisodesAndMissingCoordinates() throws {
        let json = """
        [{"id":"a","name":"A","geo":[35,139],"ep":"SP","origin":"Example","originURL":"https://example.com"},
         {"id":"b","name":"B","ep":1},{"id":"c","name":"C","geo":"invalid"}]
        """
        let points = try JSONDecoder().decode([AnitabiDetailPoint].self, from: Data(json.utf8))
        #expect(points.count == 3 && points[0].geo == [35,139])
        #expect(points[1].geo == nil && points[2].geo == nil)
        #expect(points[0].origin == "Example")
    }

    @Test func liteMetadataDoesNotDecodeLitePoints() throws {
        let json = """
        {"id":7,"title":"Work","pointsLength":42,"litePoints":[{"ep":"SP"}]}
        """
        let work = try JSONDecoder().decode(AnitabiBangumiResponse.self, from: Data(json.utf8))
        #expect(work.pointsLength == 42 && work.litePoints.isEmpty)
    }

    @Test func moreThanTenDetailsAndProvenanceSurviveSaving() throws {
        let points = (0..<14).map { index in
            var point = AnitabiLitePoint(id: String(index), cn: nil, name: "Spot", image: nil, ep: nil, s: nil, geo: [35,139])
            point.origin = "Example"; point.originURL = "https://example.com"
            return point
        }
        let work = AnitabiBangumiResponse(id: 7, cn: nil, title: "Work", city: "Tokyo", cover: nil, geo: [], litePoints: points)
        let result = try PilgrimageImportRepository().makePlan(from: work)
        #expect(result.plan.spots.count == 14)
        let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])
        let store = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        try ImportedPlanSaveService().save(result.plan, in: ModelContext(store))
        let saved = try #require(ModelContext(store).fetch(FetchDescriptor<PilgrimageSpot>()).first)
        #expect(saved.anitabiOrigin == "Example" && saved.anitabiOriginURL == "https://example.com")
    }
}

@MainActor
struct WorkSearchTests {
    private func metadata(_ id: Int, count: Int?) -> AnitabiBangumiResponse {
        AnitabiBangumiResponse(id: id, cn: nil, title: "Work", city: nil, cover: nil, geo: [], litePoints: [], pointsLength: count)
    }
    @Test func searchFiltersZeroPreservesUnknownAndLoadsNextPage() async {
        let model = ImportPlanViewModel(lookup: { id in
            if id == 2 { throw AnitabiAPIError.badStatusCode(503) }
            return metadata(id, count: id == 1 ? 0 : 4)
        }, search: { _, offset in
            let ids = offset == 0 ? [1, 2] : [3]
            return BangumiSearchPage(data: ids.map { BangumiSubject(id: $0, name: "Work", name_cn: nil, images: nil) }, total: 3, limit: 2, offset: offset)
        })
        model.searchText = "work"
        await model.searchWorks()
        #expect(model.searchResults.map(\.id) == [2] && model.hasMore)
        #expect(model.searchResults.first?.availability == .unknown)
        await model.searchWorks(loadMore: true)
        #expect(model.searchResults.map(\.id) == [2,3] && !model.hasMore)
    }
    @Test func availabilityRetryAndIncompleteDetailCount() async {
        let model = ImportPlanViewModel(fetch: { _ in
            var response = metadata(7, count: 20)
            response.litePoints = [AnitabiLitePoint(id: "a", cn: nil, name: "Spot", image: nil, ep: nil, s: nil, geo: [35,139])]
            return response
        }, lookup: { id in metadata(id, count: 3) }, search: { _, offset in
            BangumiSearchPage(data: [BangumiSubject(id: 7, name: "Work", name_cn: nil, images: nil)], total: 1, limit: 20, offset: offset)
        })
        model.searchText = "work"
        await model.searchWorks()
        await model.retryAvailability(7)
        #expect(model.searchResults.first?.availability == .available)
        await model.chooseWork(7, excluding: [])
        #expect(model.potentiallyIncomplete && model.selectedSpots().count == 1)
    }
    @Test func staleSearchDoesNotRestoreResults() async throws {
        let model = ImportPlanViewModel(lookup: { id in metadata(id, count: 2) }, search: { _, offset in
            try await Task.sleep(for: .milliseconds(50))
            return BangumiSearchPage(data: [BangumiSubject(id: 1, name: "Old", name_cn: nil, images: nil)], total: 1, limit: 20, offset: offset)
        })
        model.searchText = "old"
        let pending = Task { await model.searchWorks() }
        try await Task.sleep(for: .milliseconds(10))
        model.searchText = "new"
        await pending.value
        #expect(model.searchResults.isEmpty && !model.searchLoading && !model.searched)
    }
    @Test func idLookupShowsWorkBeforeSelecting() async {
        let model = ImportPlanViewModel(lookup: { id in metadata(id, count: 3) })
        model.subjectIDText = "7"
        await model.findWorkByID()
        #expect(model.searchResults.first?.id == 7 && model.importedPlan == nil)
        model.subjectIDText = "bad"
        await model.findWorkByID()
        #expect(model.errorMessage != nil)
    }
}
