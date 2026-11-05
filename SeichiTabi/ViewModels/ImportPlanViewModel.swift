import Foundation
import Observation

@MainActor
@Observable
final class ImportPlanViewModel {
    var subjectIDText = "" {
        didSet { if subjectIDText != oldValue { cancelImport() } }
    }
    private(set) var importedPlan: PilgrimagePlan?
    private(set) var skippedSpotCount = 0
    private(set) var duplicateSpotCount = 0
    private(set) var selectedSources = Set<AnitabiSourceKey>()
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    struct SearchItem: Identifiable {
        enum Availability { case available, unknown }
        let subject: BangumiSubject
        var availability: Availability
        var id: Int { subject.id }
    }
    var searchText = "" { didSet { if oldValue != searchText { invalidateSearch() } } }
    private(set) var searchResults: [SearchItem] = []
    private(set) var searchLoading = false
    private(set) var searched = false
    private(set) var searchError: String?
    private(set) var hasMore = false
    private var searchOffset = 0
    private var searchToken = UUID()
    private let lookup: (Int) async throws -> AnitabiBangumiResponse
    private let search: (String, Int) async throws -> BangumiSearchPage
    private(set) var potentiallyIncomplete = false

    private func invalidateSearch() {
        searchToken = UUID(); searchResults = []; searchOffset = 0
        hasMore = false; searchLoading = false; searchError = nil; searched = false
        cancelImport()
    }

    func searchWorks(loadMore: Bool = false) async {
        guard !searchLoading else { return }
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { searchError = "Enter a work title."; return }
        if !loadMore { searchResults = []; searchOffset = 0; hasMore = false }
        let token = searchToken
        searchLoading = true; searchError = nil
        defer { if searchToken == token { searchLoading = false } }
        do {
            let page = try await search(keyword, searchOffset)
            guard searchToken == token else { return }
            for subject in page.data {
                let availability: SearchItem.Availability
                do {
                    let lite = try await lookup(subject.id)
                    guard searchToken == token else { return }
                    if lite.pointsLength == 0 { continue }
                    availability = lite.pointsLength == nil ? .unknown : .available
                } catch let error as AnitabiAPIError {
                    guard searchToken == token else { return }
                    _ = error
                    availability = .unknown
                } catch {
                    guard searchToken == token else { return }
                    availability = .unknown
                }
                if !searchResults.contains(where: { $0.id == subject.id }) {
                    searchResults.append(SearchItem(subject: subject, availability: availability))
                }
            }
            searched = true
            searchOffset = page.offset + page.data.count
            hasMore = !page.data.isEmpty && searchOffset < page.total
        } catch {
            guard searchToken == token else { return }
            searchError = "Search failed: \(error.localizedDescription)"
        }
    }

    func retryAvailability(_ id: Int) async {
        let token = searchToken
        do {
            let lite = try await lookup(id)
            guard token == searchToken, let index = searchResults.firstIndex(where: { $0.id == id }) else { return }
            if lite.pointsLength == 0 { searchResults.remove(at: index) }
            else if lite.pointsLength != nil { searchResults[index].availability = .available }
        } catch { guard token == searchToken else { return }; searchError = "Could not check availability: \(error.localizedDescription)" }
    }

    func cancelAll() {
        searchToken = UUID(); searchLoading = false
        cancelImport()
    }

    func findWorkByID() async {
        guard !isLoading else { return }
        cancelImport()
        guard let id = Int(subjectIDText), id > 0 else { errorMessage = "Please enter a valid subject ID"; return }
        let token = requestID
        isLoading = true
        defer { if token == requestID { isLoading = false } }
        do {
            let work = try await lookup(id)
            guard token == requestID else { return }
            let subject = BangumiSubject(id: work.id, name: work.title, name_cn: work.cn,
                images: work.cover.map { BangumiSubject.Images(common: $0) })
            searched = true
            searchResults = [SearchItem(subject: subject, availability: work.pointsLength == 0 ? .unknown : .available)]
            hasMore = false
        } catch {
            guard token == requestID else { return }
            errorMessage = "Failed to find work: \(error.localizedDescription)"
        }
    }

    func chooseWork(_ id: Int, excluding existing: Set<AnitabiSourceKey>) async {
        subjectIDText = String(id)
        await importBangumi(excluding: existing)
    }

    private let fetch: (Int) async throws -> AnitabiBangumiResponse
    private let repository = PilgrimageImportRepository()
    private var requestID = UUID()

    init(fetch: @escaping (Int) async throws -> AnitabiBangumiResponse = {
        let api = AnitabiAPIService()
        var work = try await api.fetchBangumiLite(subjectID: $0)
        let details = try await api.fetchDetails(subjectID: $0)
        work.litePoints = details.map { point in
            var mapped = AnitabiLitePoint(id: point.id, cn: point.cn, name: point.name,
                image: point.image, ep: nil, s: nil, geo: point.geo ?? [])
            mapped.origin = point.origin; mapped.originURL = point.originURL
            return mapped
        }
        return work
    }, lookup: @escaping (Int) async throws -> AnitabiBangumiResponse = {
        try await AnitabiAPIService().fetchBangumiLite(subjectID: $0)
    }, search: @escaping (String, Int) async throws -> BangumiSearchPage = {
        try await AnitabiAPIService().search($0, offset: $1)
    }) { self.fetch = fetch; self.lookup = lookup; self.search = search }

    func cancelImport() {
        requestID = UUID()
        isLoading = false
        importedPlan = nil
        skippedSpotCount = 0
        duplicateSpotCount = 0
        selectedSources = []
        errorMessage = nil
        potentiallyIncomplete = false
    }

    func selectedSpots(excluding existing: Set<AnitabiSourceKey> = []) -> [PilgrimageSpot] {
        (importedPlan?.spots ?? []).filter {
            guard let key = $0.anitabiSourceKey else { return false }
            return selectedSources.contains(key) && !existing.contains(key)
        }
    }

    func selectAll(excluding existing: Set<AnitabiSourceKey> = []) {
        selectedSources = Set((importedPlan?.spots ?? []).compactMap(\.anitabiSourceKey)).subtracting(existing)
    }

    func clearSelection() { selectedSources = [] }

    func toggle(_ key: AnitabiSourceKey, excluding existing: Set<AnitabiSourceKey> = []) {
        guard !existing.contains(key),
              importedPlan?.spots.contains(where: { $0.anitabiSourceKey == key }) == true else { return }
        if selectedSources.contains(key) { selectedSources.remove(key) }
        else { selectedSources.insert(key) }
    }

    func importBangumi(excluding existing: Set<AnitabiSourceKey> = []) async {
        guard !isLoading else { return }
        cancelImport()
        guard let subjectID = Int(subjectIDText), subjectID > 0 else {
            errorMessage = "Please enter a valid subject ID"
            return
        }
        let currentRequest = requestID
        isLoading = true
        defer { if requestID == currentRequest { isLoading = false } }
        do {
            let response = try await fetch(subjectID)
            guard requestID == currentRequest else { return }
            try Task.checkCancellation()
            let result = try repository.makePlan(from: response)
            potentiallyIncomplete = response.pointsLength.map { $0 > response.litePoints.count } ?? false
            importedPlan = result.plan
            skippedSpotCount = result.skippedSpotCount
            duplicateSpotCount = result.duplicateSpotCount
            selectAll(excluding: existing)
        } catch {
            guard requestID == currentRequest else { return }
            if error is CancellationError { return }
            errorMessage = "Failed to fetch data: \(error.localizedDescription)"
        }
    }
}
