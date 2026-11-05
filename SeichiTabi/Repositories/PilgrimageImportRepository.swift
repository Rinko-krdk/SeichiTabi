import Foundation

struct PilgrimageImportResult {
    let plan: PilgrimagePlan
    let skippedSpotCount: Int
    let duplicateSpotCount: Int
}

enum PilgrimageImportError: LocalizedError {
    case noValidSpots
    case noSelection
    case invalidSource
    case invalidPlanFields
    case targetUnavailable

    var errorDescription: String? {
        switch self {
        case .noValidSpots: return "No spots with valid coordinates were found. This plan cannot be imported."
        case .noSelection: return "Select at least one new spot to import."
        case .invalidSource: return "Some selected spots have missing or invalid Anitabi source information. Fetch the work again."
        case .invalidPlanFields: return "Enter a plan name and destination."
        case .targetUnavailable: return "This plan is no longer available. Nothing was imported."
        }
    }
}

final class PilgrimageImportRepository {
    func makePlan(from response: AnitabiBangumiResponse) throws -> PilgrimageImportResult {
        guard response.id > 0 else { throw PilgrimageImportError.invalidSource }
        let candidates = makeSpots(from: response)
        var seen = Set<AnitabiSourceKey>()
        let spots = candidates.filter { spot in
            guard let key = spot.anitabiSourceKey else { return false }
            return seen.insert(key).inserted
        }
        guard !spots.isEmpty else { throw PilgrimageImportError.noValidSpots }
        let plan = PilgrimagePlan(
            animeTitle: response.cn ?? response.title,
            destination: response.city ?? "", date: Date(), coverImageURL: response.cover
        )
        plan.spots = spots
        return PilgrimageImportResult(plan: plan,
            skippedSpotCount: response.litePoints.count - candidates.count,
            duplicateSpotCount: candidates.count - spots.count)
    }

    func makeSpots(from response: AnitabiBangumiResponse) -> [PilgrimageSpot] {
        response.litePoints.compactMap { point in
            guard point.geo.count >= 2,
                  SpotCoordinate(latitude: point.geo[0], longitude: point.geo[1]).isValid,
                  let source = AnitabiSourceKey(bangumiID: response.id, pointID: point.id) else { return nil }
            let spot = PilgrimageSpot(name: point.cn ?? point.name, address: response.city ?? "",
                latitude: point.geo[0], longitude: point.geo[1], imageURL: point.image,
                anitabiBangumiID: source.bangumiID, anitabiPointID: source.pointID,
                sourceAnimeTitle: response.cn ?? response.title)
            spot.anitabiOrigin = point.origin
            spot.anitabiOriginURL = point.originURL
            return spot
        }
    }
}
