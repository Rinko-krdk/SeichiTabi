import Foundation
import Testing
@testable import SeichiTabi

@MainActor
struct CoordinateImportTests {
    private func response(_ coordinates: [[Double]]) -> AnitabiBangumiResponse {
        AnitabiBangumiResponse(id: 1, cn: nil, title: "Anime", city: "Tokyo", cover: nil, geo: [],
            litePoints: coordinates.enumerated().map { index, geo in
                AnitabiLitePoint(id: "\(index)", cn: nil, name: "Spot \(index)", image: nil, ep: nil, s: nil, geo: geo)
            })
    }

    @Test func parsingRequiresCompleteFiniteDecimalInput() {
        let en = Locale(identifier: "en_US")
        let de = Locale(identifier: "de_DE")
        for value in ["", " ", "1x", "1 2", "1,000", "1.2.3", "NaN", "Infinity", "1e2", "12\n34"] {
            #expect(SpotCoordinate.parse(value, locale: en) == nil)
        }
        #expect(SpotCoordinate.parse(" -35.75 ", locale: en) == -35.75)
        #expect(SpotCoordinate.parse("-35,75", locale: de) == -35.75)
        #expect(SpotCoordinate.parse("-35.75", locale: de) == -35.75)
        #expect(SpotCoordinate.parse("1.234,56", locale: de) == nil)
        #expect(SpotCoordinate.from(latitude: "0", longitude: "0", locale: en) == SpotCoordinate(latitude: 0, longitude: 0))
        #expect(SpotCoordinate.from(latitude: "91", longitude: "0", locale: en) == nil)
    }

    @Test func storedDecimalDraftsPreserveSmallAndBoundaryValues() {
        for value in [0.0, -0.0, 35.7295, -90, 180, 1e-20, -1e-7, Double.leastNonzeroMagnitude] {
            #expect(SpotCoordinate.parse(SpotCoordinate.text(for: value), locale: Locale(identifier: "en_US")) == value)
        }
    }

    @Test func boundariesAndNonfiniteCoordinates() {
        for lat in [-90.0, 0, 90] {
            for lon in [-180.0, 0, 180] { #expect(SpotCoordinate(latitude: lat, longitude: lon).isValid) }
        }
        for lat in [-90.001, 90.001, .nan, .infinity, -.infinity] {
            #expect(!SpotCoordinate(latitude: lat, longitude: 0).isValid)
        }
        for lon in [-180.001, 180.001, .nan, .infinity, -.infinity] {
            #expect(!SpotCoordinate(latitude: 0, longitude: lon).isValid)
        }
    }

    @Test func mapperFiltersInvalidCoordinatesAndCountsSkips() throws {
        let result = try PilgrimageImportRepository().makePlan(from: response([
            [35, 139], [], [35], [91, 0], [0, 181], [.nan, 0], [0, .infinity], [-90, 180], [0, 0]
        ]))
        #expect(result.skippedSpotCount == 6 && result.plan.spots.count == 3)
        #expect(result.plan.spots.map(\.name) == ["Spot 0", "Spot 7", "Spot 8"])
        #expect(result.plan.animeTitle == "Anime" && result.plan.destination == "Tokyo")
        for geo in [[], [[91.0, 0]], [[35.0]]] as [[[Double]]] {
            #expect(throws: PilgrimageImportError.self) { try PilgrimageImportRepository().makePlan(from: response(geo)) }
        }
    }

    @Test func newImportClearsOldResultAndInvalidIDCannotReuseIt() async {
        let valid = response([[35, 139], [91, 0]])
        let model = ImportPlanViewModel(fetch: { _ in valid })
        model.subjectIDText = "1"
        await model.importBangumi()
        #expect(model.importedPlan?.spots.count == 1 && model.skippedSpotCount == 1)
        model.subjectIDText = "bad"
        #expect(model.importedPlan == nil && model.skippedSpotCount == 0)
        await model.importBangumi()
        #expect(model.importedPlan == nil && model.errorMessage != nil && !model.isLoading)
    }

    @Test func failedAndEmptyImportsClearPreviousResults() async {
        enum Failure: Error { case offline }
        var attempt = 0
        let valid = response([[35, 139]])
        let invalid = response([[91, 0]])
        let model = ImportPlanViewModel(fetch: { _ in
            attempt += 1
            if attempt == 1 { return valid }
            if attempt == 2 { return invalid }
            throw Failure.offline
        })
        model.subjectIDText = "1"
        await model.importBangumi()
        #expect(model.importedPlan != nil)
        await model.importBangumi()
        #expect(model.importedPlan == nil && model.errorMessage != nil && model.skippedSpotCount == 0)
        await model.importBangumi()
        #expect(model.importedPlan == nil && model.errorMessage != nil && !model.isLoading)
    }

    @Test func olderResponseCannotEndOrOverwriteANewerImport() async {
        var requests: [Int: CheckedContinuation<AnitabiBangumiResponse, any Error>] = [:]
        let model = ImportPlanViewModel(fetch: { id in
            try await withCheckedThrowingContinuation { requests[id] = $0 }
        })
        model.subjectIDText = "1"
        let older = Task { await model.importBangumi() }
        while requests[1] == nil { await Task.yield() }
        model.subjectIDText = "2"
        let newer = Task { await model.importBangumi() }
        while requests[2] == nil { await Task.yield() }
        requests[1]?.resume(returning: response([[35, 139], [0, 0]]))
        await older.value
        #expect(model.isLoading && model.importedPlan == nil)
        requests[2]?.resume(returning: response([[0, 0]]))
        await newer.value
        #expect(!model.isLoading && model.importedPlan?.spots.count == 1)
    }

    @Test func cancelledAndStaleResponsesCannotRestoreResults() async {
        let valid = response([[35, 139]])
        var continuation: CheckedContinuation<AnitabiBangumiResponse, any Error>?
        var calls = 0
        let model = ImportPlanViewModel(fetch: { _ in
            calls += 1
            return try await withCheckedThrowingContinuation { continuation = $0 }
        })
        model.subjectIDText = "1"
        let pending = Task { await model.importBangumi() }
        while continuation == nil { await Task.yield() }
        await model.importBangumi() // Repeated imports while loading are ignored.
        #expect(calls == 1 && model.isLoading)
        model.cancelImport()
        continuation?.resume(returning: valid)
        await pending.value
        #expect(model.importedPlan == nil && !model.isLoading && model.skippedSpotCount == 0)

        continuation = nil
        let cancelled = Task { await model.importBangumi() }
        while continuation == nil { await Task.yield() }
        cancelled.cancel()
        continuation?.resume(returning: valid)
        await cancelled.value
        #expect(model.importedPlan == nil && model.errorMessage == nil && !model.isLoading)
    }
}
