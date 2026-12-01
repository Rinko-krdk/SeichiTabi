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

@MainActor
struct AnitabiSpotPickerTests {
    private let work = BangumiSubject(id: 7, name: "Original", name_cn: "Work", images: nil)
    private let anotherWork = BangumiSubject(id: 8, name: "Another Work", name_cn: nil, images: nil)

    private func points(_ json: String) throws -> [AnitabiDetailPoint] {
        try JSONDecoder().decode([AnitabiDetailPoint].self, from: Data(json.utf8))
    }

    @Test func listsUniqueCandidatesEvenWithoutValidCoordinates() async throws {
        let details = try points("""
        [{"id":"a","name":"Original spot","cn":"Translated spot","geo":[35,139],
          "image":"https://image.anitabi.cn/example.jpg","origin":"Example",
          "originURL":"https://www.anitabi.cn/map?bangumiId=7&pid=a"},
         {"id":"b","name":"Missing coordinate","geo":null},
         {"id":"c","name":"Invalid coordinate","geo":[91,139],
          "originURL":"https://www.google.com/maps/d/viewer?ll=35%2C139"},
         {"id":"d","name":"Invalid coordinate type","geo":"invalid"},
         {"id":"a","name":"Duplicate"},
         {"id":" ","name":"Invalid ID"},
         {"id":"e","name":"  "}]
        """)
        let model = AnitabiSpotPickerViewModel(fetchDetails: { _ in details })
        await model.chooseWork(work)
        guard case .loaded(let candidates) = model.details else {
            Issue.record("Expected a list of candidates")
            return
        }
        #expect(candidates.map(\.id.pointID) == ["a", "b", "c", "d"])
        #expect(candidates.map(\.coordinate) == [SpotCoordinate(latitude: 35, longitude: 139), nil, nil, nil])
        let first = try #require(candidates.first)
        #expect(first.name == "Translated spot" && first.source.workTitle == "Work")
        #expect(first.mapURL?.absoluteString == "https://www.anitabi.cn/map?bangumiId=7&pid=a")
        #expect(first.source.imageURL?.host == "image.anitabi.cn")
        #expect(candidates.first(where: { $0.id.pointID == "c" })?.mapURL?.absoluteString == "https://anitabi.cn/map?bangumiId=7")
    }

    @Test func titleSearchPaginatesIndependentlyOfDetailsAndCanRetry403() async {
        var detailRequests: [Int] = []
        let model = AnitabiSpotPickerViewModel(search: { keyword, offset in
            #expect(keyword == "Work")
            return BangumiSearchPage(data: offset == 0 ? [work] : [anotherWork],
                total: 2, limit: 1, offset: offset)
        }, fetchDetails: { id in
            detailRequests.append(id)
            if detailRequests.count == 1 { throw AnitabiAPIError.badStatusCode(403) }
            return []
        })
        model.searchText = " Work "
        await model.searchWorks()
        #expect(model.searchResults.map(\.id) == [7] && model.hasMore)
        await model.searchWorks(loadMore: true)
        #expect(model.searchResults.map(\.id) == [7, 8] && !model.hasMore)
        #expect(detailRequests.isEmpty)
        await model.chooseWork(work)
        guard case .failed(let error) = model.details else {
            Issue.record("Expected a failure for 403")
            return
        }
        #expect(error.contains("403") && model.work?.id == work.id)
        await model.chooseWork(work)
        guard case .loaded(let candidates) = model.details else {
            Issue.record("Expected the retry to return an empty list")
            return
        }
        #expect(candidates.isEmpty && detailRequests == [7, 7])
    }

    @Test func oldResponsesCannotReplaceCurrentWorkOrRestoreCancelledState() async throws {
        let old = try points("""
        [{"id":"old","name":"Old spot"}]
        """)
        let new = try points("""
        [{"id":"new","name":"New spot"}]
        """)
        let (started, signal) = AsyncStream.makeStream(of: Void.self)
        var events = started.makeAsyncIterator()
        var pending: CheckedContinuation<[AnitabiDetailPoint], Never>?
        let model = AnitabiSpotPickerViewModel(fetchDetails: { id in
            if id == 8 { return new }
            return await withCheckedContinuation {
                pending = $0
                signal.yield(())
            }
        })
        let oldRequest = Task { await model.chooseWork(work) }
        _ = await events.next()
        await model.chooseWork(anotherWork)
        pending?.resume(returning: old)
        await oldRequest.value
        guard case .loaded(let candidates) = model.details else {
            Issue.record("Expected the new work to stay loaded")
            return
        }
        #expect(model.work?.id == 8 && candidates.map(\.id.pointID) == ["new"])
        let cancelledRequest = Task { await model.chooseWork(work) }
        _ = await events.next()
        model.cancel()
        pending?.resume(returning: old)
        await cancelledRequest.value
        #expect(model.work == nil && model.details == nil)
        signal.finish()
    }

    @Test func supplementedSpotPersistsAndDeduplicatesPerPlan() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let schema = Schema([PilgrimagePlan.self, PilgrimageSpot.self, VisitLog.self])
        let config = ModelConfiguration(url: directory.appending(path: "Anitabi.store"))
        let point = try #require(try points("""
        [{"id":"p","name":"Spot","image":"https://image.anitabi.cn/example.jpg",
          "origin":"Example","originURL":"https://example.com/source"}]
        """).first)
        let candidate = try #require(AnitabiSpotCandidate(point: point, work: work))
        #expect(candidate.coordinate == nil)
        let draft = SpotDraft(name: "Confirmed spot", address: "Confirmed address",
            coordinate: SpotCoordinate(latitude: 34.9, longitude: 135.8), isFavorite: false, isVisited: false,
            anitabiSource: candidate.source)
        do {
            let store = try ModelContainer(for: schema, configurations: config)
            let context = ModelContext(store)
            context.autosaveEnabled = false
            let target = PilgrimagePlan(animeTitle: "Target", destination: "Uji", date: .now)
            let other = PilgrimagePlan(animeTitle: "Other", destination: "Uji", date: .now)
            let deleted = PilgrimagePlan(animeTitle: "Deleted", destination: "Uji", date: .now)
            context.insert(target)
            context.insert(other)
            context.insert(deleted)
            try context.save()

            struct SaveFailure: Error {}
            let failing = SpotSaveService(persist: { _ in throw SaveFailure() })
            #expect(throws: SaveFailure.self) { try failing.add(draft, to: target, in: context) }
            #expect(target.spots.isEmpty)
            try SpotSaveService().add(draft, to: target, in: context)
            #expect(throws: SpotSaveError.duplicateSource) { try SpotSaveService().add(draft, to: target, in: context) }
            try SpotSaveService().add(draft, to: other, in: context)

            let unavailableContext = ModelContext(store)
            #expect(throws: SpotSaveError.targetUnavailable) {
                try SpotSaveService().add(draft, to: target, in: unavailableContext)
            }
            let deletedID = deleted.id
            let query = FetchDescriptor<PilgrimagePlan>(predicate: #Predicate { $0.id == deletedID })
            let storedPlan = try #require(unavailableContext.fetch(query).first)
            unavailableContext.delete(storedPlan)
            try unavailableContext.save()
            #expect(throws: SpotSaveError.targetUnavailable) {
                try SpotSaveService().add(draft, to: deleted, in: context)
            }
            let manual = SpotDraft(name: "Manual", address: "", coordinate: draft.coordinate,
                isFavorite: false, isVisited: false)
            try SpotSaveService().add(manual, to: other, in: context)
        }
        let reopened = try ModelContainer(for: schema, configurations: config)
        let plans = try ModelContext(reopened).fetch(FetchDescriptor<PilgrimagePlan>())
        let target = try #require(plans.first { $0.animeTitle == "Target" })
        let other = try #require(plans.first { $0.animeTitle == "Other" })
        #expect(plans.count == 2)
        #expect(target.spots.count == 1 && other.spots.count == 2)
        let saved = try #require(target.spots.first)
        #expect(saved.name == "Confirmed spot" && saved.address == "Confirmed address")
        #expect(saved.latitude == 34.9 && saved.longitude == 135.8)
        #expect(saved.anitabiSourceKey == candidate.id && saved.sourceAnimeTitle == "Work")
        #expect(saved.anitabiOrigin == "Example" && saved.anitabiOriginURL == "https://example.com/source")
        #expect(saved.imageURL == "https://image.anitabi.cn/example.jpg" && saved.referencePhotoData == nil)
        #expect(other.spots.first { $0.name == "Manual" }?.anitabiSourceKey == nil)
    }
}
