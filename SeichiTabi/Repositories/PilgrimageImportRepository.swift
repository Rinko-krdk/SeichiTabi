import Foundation

struct PilgrimageImportResult {
    let plan: PilgrimagePlan
    let skippedSpotCount: Int
}

enum PilgrimageImportError: LocalizedError {
    case noValidSpots
    var errorDescription: String? { "No spots with valid coordinates were found. This plan cannot be imported." }
}

final class PilgrimageImportRepository {
    func makePlan(from response: AnitabiBangumiResponse) throws -> PilgrimageImportResult {
        let spots = makeSpots(from: response)
        guard !spots.isEmpty else { throw PilgrimageImportError.noValidSpots }
        let plan = PilgrimagePlan(
            animeTitle: response.cn ?? response.title,
            destination: response.city ?? "", date: Date(),
            coverImageURL: response.cover
        )
        plan.spots = spots
        return PilgrimageImportResult(plan: plan, skippedSpotCount: response.litePoints.count - spots.count)
    }

    func makeSpots(from response: AnitabiBangumiResponse) -> [PilgrimageSpot] {
        response.litePoints.compactMap { point in
            guard point.geo.count >= 2,
                  SpotCoordinate(latitude: point.geo[0], longitude: point.geo[1]).isValid else { return nil }
            return PilgrimageSpot(name: point.cn ?? point.name, address: response.city ?? "",
                                  latitude: point.geo[0], longitude: point.geo[1], imageURL: point.image)
        }
    }
}
