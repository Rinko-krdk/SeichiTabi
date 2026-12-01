import Foundation
import Observation

@MainActor
@Observable
final class AnitabiSpotPickerViewModel {
    enum Details {
        case loading
        case loaded([AnitabiSpotCandidate])
        case failed(String)
    }

    var searchText = "" {
        didSet {
            guard searchText != oldValue else { return }
            searchRequest = UUID()
            searchResults = []
            searchError = nil
            isSearching = false
            hasSearched = false
            hasMore = false
            nextOffset = 0
            clearWork()
        }
    }

    private(set) var searchResults: [BangumiSubject] = []
    private(set) var searchError: String?
    private(set) var isSearching = false
    private(set) var hasSearched = false
    private(set) var hasMore = false
    private(set) var work: BangumiSubject?
    private(set) var details: Details?

    private var searchRequest = UUID()
    private var detailRequest = UUID()
    private var nextOffset = 0
    private let search: (String, Int) async throws -> BangumiSearchPage
    private let fetchDetails: (Int) async throws -> [AnitabiDetailPoint]

    init(
        search: @escaping (String, Int) async throws -> BangumiSearchPage = {
            try await AnitabiAPIService().search($0, offset: $1)
        },
        fetchDetails: @escaping (Int) async throws -> [AnitabiDetailPoint] = {
            try await AnitabiAPIService().fetchDetails(subjectID: $0)
        }
    ) {
        self.search = search
        self.fetchDetails = fetchDetails
    }

    func searchWorks(loadMore: Bool = false) async {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty, !isSearching, !loadMore || hasMore else { return }
        if !loadMore {
            searchResults = []
            hasSearched = false
            hasMore = false
            nextOffset = 0
            clearWork()
        }
        let request = UUID()
        searchRequest = request
        isSearching = true
        searchError = nil
        defer { if searchRequest == request { isSearching = false } }
        do {
            let page = try await search(keyword, nextOffset)
            guard searchRequest == request else { return }
            try Task.checkCancellation()
            var seen = Set(searchResults.map(\.id))
            searchResults.append(contentsOf: page.data.filter { $0.id > 0 && seen.insert($0.id).inserted })
            nextOffset = page.offset + page.data.count
            hasMore = !page.data.isEmpty && nextOffset < page.total
            hasSearched = true
        } catch is CancellationError {
            return
        } catch {
            guard searchRequest == request else { return }
            searchError = error.localizedDescription
        }
    }

    func chooseWork(_ work: BangumiSubject) async {
        let request = UUID()
        detailRequest = request
        self.work = work
        details = .loading
        do {
            let points = try await fetchDetails(work.id)
            guard detailRequest == request else { return }
            try Task.checkCancellation()
            var seen = Set<AnitabiSourceKey>()
            let candidates = points.compactMap { point -> AnitabiSpotCandidate? in
                guard let candidate = AnitabiSpotCandidate(point: point, work: work),
                      seen.insert(candidate.id).inserted else { return nil }
                return candidate
            }
            details = .loaded(candidates)
        } catch is CancellationError {
            if detailRequest == request { clearWork() }
        } catch {
            guard detailRequest == request else { return }
            details = .failed(error.localizedDescription)
        }
    }

    func clearWork() {
        detailRequest = UUID()
        work = nil
        details = nil
    }

    func cancel() {
        searchRequest = UUID()
        isSearching = false
        clearWork()
    }
}
