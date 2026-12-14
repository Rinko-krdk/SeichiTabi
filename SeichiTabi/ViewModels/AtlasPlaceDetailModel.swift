import Foundation
import ImageIO
import Observation
import UIKit

@Observable
final class AtlasPlaceDetailModel {
    enum ImageState {
        case loading, available(UIImage), unavailable, failed
    }

    enum WeatherState {
        case loading
        case unavailable
        case available(symbol: String, temperature: String, description: String)
    }

    private(set) var imageState = ImageState.loading
    private(set) var detail: AtlasSpotDetail?
    private(set) var publicTitle: String?
    private(set) var workIcon: AtlasArtwork?
    private(set) var credit: String?
    private(set) var imageSource: String?
    private(set) var referenceImageURL: URL?
    private(set) var sourceURL: URL?
    private(set) var contributor: String?
    private(set) var detailError: String?
    private(set) var nearby: [AtlasNearbyLocation] = []
    private(set) var nearbyNames: [AnitabiSourceKey: String] = [:]
    let weather = WeatherState.unavailable
    private var hasLoadedImage = false
    private var attemptedImageReference: String?

    var snapshot: AtlasPlaceSnapshot {
        AtlasPlaceSnapshot(imageURL: referenceImageURL,
                           origin: credit ?? detail?.credit ?? imageSource,
                           originURL: sourceURL ?? detail?.sourceLink)
    }

    func load(point: AtlasPoint, atlas: AtlasViewModel) async {
        do { detail = try await atlas.store.detail(for: point.id) }
        catch { detailError = error.localizedDescription }
        guard !Task.isCancelled else { return }
        workIcon = await atlas.media.icons(for: [point.id.bangumiID])[point.id.bangumiID]
        if let work = atlas.index?.worksByID[point.id.bangumiID] {
            nearby = AtlasNearbyLocation.nearest(to: point, in: work)
        }
        var names: [AnitabiSourceKey: String] = [:]
        for location in nearby {
            guard !Task.isCancelled else { return }
            if let row = try? await atlas.store.detail(for: location.id) {
                names[location.id] = row.name ?? row.localizedName
            }
        }
        if !Task.isCancelled { nearbyNames = names }
        guard !Task.isCancelled else { return }
        if !hasLoadedImage || (detail?.imageReference != nil
            && detail?.imageReference != attemptedImageReference) {
            await loadImage(point: point, atlas: atlas)
        }
    }

    func loadImage(point: AtlasPoint, atlas: AtlasViewModel) async {
        imageState = .loading
        attemptedImageReference = detail?.imageReference
        do {
            if let local = await atlas.media.screenshot(for: point.id) {
                try Task.checkCancellation()
                referenceImageURL = nil
                credit = local.credit
                imageSource = local.source
                imageState = .available(UIImage(cgImage: local.image))
            } else if let detail, let network = atlas.network, network.screenshotURL(for: detail) != nil {
                referenceImageURL = network.screenshotURL(for: detail)
                credit = detail.credit
                contributor = detail.contributorID
                sourceURL = detail.sourceLink
                imageSource = "Anitabi"
                try decodeImage(await network.screenshot(for: detail))
            } else if let service = atlas.publicScreenshots,
                      let reference = try await service.reference(for: point.id) {
                try Task.checkCancellation()
                publicTitle = reference.title
                referenceImageURL = reference.imageURL
                credit = reference.credit
                sourceURL = reference.sourceURL
                imageSource = "Anitabi"
                try decodeImage(await AnitabiAtlasClient.publicScreenshot(for: reference))
            } else {
                try Task.checkCancellation()
                imageState = .unavailable
            }
            hasLoadedImage = true
        } catch {
            if !Task.isCancelled {
                imageState = .failed
                hasLoadedImage = true
            }
        }
    }

    private func decodeImage(_ data: Data) throws {
        try Task.checkCancellation()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = AtlasArtwork.thumbnail(from: source, maxPixels: 1_200) else {
            throw AnitabiAtlasClient.FetchError.invalidImage
        }
        imageState = .available(UIImage(cgImage: image))
    }
}
