import Foundation
import Observation

@Observable
final class AtlasViewModel {
    let favorites = AtlasFavorites()
    let store: AtlasCatalogueStore
    let network: AnitabiAtlasClient?
    let media = AtlasLocalMedia.local()
    let covers = AtlasWorkCovers.preview()
    let publicScreenshots = AtlasPublicScreenshots.preview()
    private(set) var index: AtlasIndex?
    private(set) var isLoading = true
    private(set) var isRefreshing = false
    private(set) var indexError: String?
    private(set) var refreshError: String?
    private(set) var detailRevision = 0
    var filter = AtlasFilter()

    init(store: AtlasCatalogueStore = .local(), network: AnitabiAtlasClient? = .authorizedPreview()) {
        self.store = store
        self.network = network
    }

    func start() async {
        guard !isRefreshing else { return }
        await loadIndex()
        await refresh()
    }

    func loadIndex() async {
        guard index == nil else { return }
        isLoading = true
        indexError = nil
        defer { isLoading = false }
        do {
            let cached = try await store.loadIndex()
            if index == nil { index = cached }
        } catch {
            indexError = error.localizedDescription
        }
    }

    func refresh(force: Bool = false) async {
        guard let network, !isRefreshing, !Task.isCancelled else { return }
        isRefreshing = true
        refreshError = nil
        defer { isRefreshing = false }
        do {
            let result = try await store.refreshIndex(using: network, force: force)
            try Task.checkCancellation()
            if result.index.revision != index?.revision {
                if let workID = filter.workID, result.index.worksByID[workID] == nil { filter.workID = nil }
                index = result.index
                detailRevision += 1
            }
            indexError = nil

            var failedShards = 0
            for shard in AtlasCatalogueStore.shardIDs {
                do {
                    if try await store.refreshShard(shard, using: network, origin: result.origin,
                                                    revision: result.index.revision, force: force) {
                        detailRevision += 1
                    }
                } catch {
                    try Task.checkCancellation()
                    failedShards += 1
                }
            }
            if failedShards > 0 {
                refreshError = String(localized: "Some location details could not be updated. Atlas will use any cached details.")
            }
        } catch {
            guard !Task.isCancelled else { return }
            refreshError = error.localizedDescription
        }
    }
}
