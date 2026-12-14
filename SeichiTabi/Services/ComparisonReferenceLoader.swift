import Foundation

/// Original reference-image bytes for a comparison plus source attribution.
nonisolated struct ComparisonReferenceImage: Sendable {
    let data: Data
    let credit: String?
    let imageURL: URL?
}

/// Resolves an Atlas reference screenshot, preferring the best original bytes that
/// the current build is allowed to read.
///
/// The lookup order mirrors `AtlasPlaceDetailModel`: bundled local media, the
/// authorized catalogue client, then the Debug public-screenshot fallback.
@MainActor
struct ComparisonReferenceLoader {
    let point: AnitabiSourceKey
    /// The Atlas session that already owns the catalogue, media and network settings.
    /// Place Detail has no Atlas session, so this loader creates local equivalents.
    let atlas: AtlasViewModel?

    func load() async throws -> ComparisonReferenceImage? {
        try Task.checkCancellation()
        let media = atlas?.media ?? AtlasLocalMedia.local()
        if let local = await media.screenshotData(for: point) {
            try Task.checkCancellation()
            return ComparisonReferenceImage(data: local.data, credit: local.credit, imageURL: nil)
        }

        let store = atlas?.store ?? AtlasCatalogueStore.local()
        let detail = try? await store.detail(for: point)
        try Task.checkCancellation()
        let network = atlas?.network ?? AnitabiAtlasClient.authorizedPreview()
        if let detail, let network, let url = network.screenshotURL(for: detail) {
            do {
                let data = try await network.screenshot(for: detail)
                try Task.checkCancellation()
                return ComparisonReferenceImage(data: data, credit: detail.credit, imageURL: url)
            } catch {
                try Task.checkCancellation()
            }
        }

        if let service = atlas?.publicScreenshots ?? AtlasPublicScreenshots.preview(),
           let reference = try await service.reference(for: point) {
            try Task.checkCancellation()
            // Ask for the original image first; the preview plan is the fallback.
            if let url = reference.highResolutionImageURL,
               let data = try? await AnitabiAtlasClient.publicScreenshot(from: url) {
                try Task.checkCancellation()
                return ComparisonReferenceImage(data: data, credit: reference.credit, imageURL: url)
            }
            let data = try await AnitabiAtlasClient.publicScreenshot(for: reference)
            try Task.checkCancellation()
            return ComparisonReferenceImage(data: data, credit: reference.credit, imageURL: reference.imageURL)
        }

        return nil
    }
}
