import CoreGraphics
import Foundation
import Observation

@Observable
final class AtlasViewModel {
    let store: AtlasCatalogueStore
    let network: AnitabiAtlasClient?
    let media = AtlasLocalMedia.local()
    let covers = AtlasWorkCovers.shared
    let publicScreenshots = AtlasPublicScreenshots.preview()
    private(set) var index: AtlasIndex?
    private(set) var isLoading = true
    private(set) var isRefreshing = false
    private(set) var indexError: String?
    private(set) var refreshError: String?
    private(set) var detailRevision = 0
    var filter = AtlasFilter()

    private static let favoriteWorksKey = "animeFavoriteWorkIDs.v1"
    private let defaults: UserDefaults
    private(set) var favoriteWorkIDs: Set<Int>

    init(store: AtlasCatalogueStore = .local(), network: AnitabiAtlasClient? = .authorizedPreview(),
         defaults: UserDefaults = .standard) {
        self.store = store
        self.network = network
        self.defaults = defaults
        favoriteWorkIDs = Set(defaults.array(forKey: Self.favoriteWorksKey) as? [Int] ?? [])
    }

    func toggleFavoriteWork(_ id: Int) {
        if !favoriteWorkIDs.insert(id).inserted {
            favoriteWorkIDs.remove(id)
        }
        defaults.set(favoriteWorkIDs.sorted(), forKey: Self.favoriteWorksKey)
    }

    func animeWorks(matching query: String, favoritesOnly: Bool) -> [AtlasWork] {
        guard let index else { return [] }
        let works = favoritesOnly ? index.works.filter { favoriteWorkIDs.contains($0.id) } : index.works
        return AtlasFilter().search(works, query: query)
    }

    func spotThumbnail(for id: AnitabiSourceKey, record: AtlasSpotDetail?,
                       onTitle: (String?) -> Void = { _ in }) async -> CGImage? {
        if let local = await self.media.localPreview(for: id, maxPixels: AtlasLocalMedia.previewPixels) { return local }
        guard !Task.isCancelled else { return nil }
        if let record, let network = self.network, let url = network.screenshotURL(for: record) {
            return await self.media.remotePreview(for: id, url: url) {
                try await network.screenshot(for: record)
            }
        }
        guard let service = self.publicScreenshots else { return nil }
        if !service.hasMetadata(for: id.bangumiID),
           let (image, title) = await self.media.cachedPublicPreview(for: id) {
            guard !Task.isCancelled else { return nil }
            onTitle(title)
            return image
        }
        guard !Task.isCancelled, let reference = await service.previewReference(for: id),
              !Task.isCancelled else { return nil }
        onTitle(reference.title)
        return await self.media.remotePreview(for: id, url: reference.imageURL, publicReference: reference) {
            try await AnitabiAtlasClient.publicScreenshot(for: reference)
        }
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
