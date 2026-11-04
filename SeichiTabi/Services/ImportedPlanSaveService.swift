import SwiftData

@MainActor
struct ImportedPlanSaveService {
    private let persist: (ModelContext) throws -> Void
    init(persist: @escaping (ModelContext) throws -> Void = { try $0.save() }) { self.persist = persist }

    func save(_ draft: PilgrimagePlan, in context: ModelContext) throws {
        guard !draft.spots.isEmpty,
              draft.spots.allSatisfy({
                  SpotCoordinate(latitude: $0.latitude, longitude: $0.longitude).isValid && $0.visitLogs.isEmpty
              }) else { throw PilgrimageImportError.noValidSpots }
        // Imported drafts have no logs and stay outside ModelContext. Each attempt gets fresh
        // objects, so a failed insert's pending deletions cannot swallow an immediate retry.
        let plan = PilgrimagePlan(animeTitle: draft.animeTitle, destination: draft.destination,
                                  date: draft.date, note: draft.note, isCompleted: draft.isCompleted,
                                  coverImageURL: draft.coverImageURL)
        plan.id = draft.id
        plan.hasStarted = draft.hasStarted
        let spots = draft.spots.map {
            PilgrimageSpot(name: $0.name, address: $0.address, latitude: $0.latitude, longitude: $0.longitude,
                           isFavorite: $0.isFavorite, isVisited: $0.isVisited, imageURL: $0.imageURL)
        }
        plan.spots = spots
        context.insert(plan)
        do { try persist(context) } catch {
            context.delete(plan)
            for spot in spots { context.delete(spot) }
            throw error
        }
    }
}
