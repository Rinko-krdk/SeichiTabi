import Foundation
import SwiftData

struct ImportSaveResult {
    let addedSpotCount: Int
    let skippedDuplicateCount: Int
}

@MainActor
struct ImportedPlanSaveService {
    private let persist: (ModelContext) throws -> Void
    init(persist: @escaping (ModelContext) throws -> Void = { try $0.save() }) { self.persist = persist }

    @discardableResult
    func save(_ draft: PilgrimagePlan, selecting selection: [PilgrimageSpot]? = nil,
              in context: ModelContext) throws -> ImportSaveResult {
        guard !draft.animeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !draft.destination.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw PilgrimageImportError.invalidPlanFields
        }
        let candidates = selection ?? draft.spots
        let unique = try uniqueSpots(candidates, excluding: [])
        guard !unique.spots.isEmpty else { throw PilgrimageImportError.noSelection }
        // Keep the original imported draft outside ModelContext. Every retry uses fresh objects.
        let plan = PilgrimagePlan(animeTitle: draft.animeTitle, destination: draft.destination,
            date: draft.date, note: draft.note, coverImageURL: draft.coverImageURL)
        plan.id = draft.id
        let spots = unique.spots.map(copySpot)
        plan.spots = spots
        context.insert(plan)
        do { try persist(context) } catch {
            context.delete(plan)
            for spot in spots { context.delete(spot) }
            throw error
        }
        return ImportSaveResult(addedSpotCount: spots.count, skippedDuplicateCount: unique.skipped)
    }

    @discardableResult
    func append(_ selection: [PilgrimageSpot], to plan: PilgrimagePlan,
                in context: ModelContext) throws -> ImportSaveResult {
        guard plan.modelContext === context, !plan.isDeleted else {
            throw PilgrimageImportError.targetUnavailable
        }
        if !context.insertedModelsArray.contains(where: { $0 === plan }) {
            let planID = plan.id
            var descriptor = FetchDescriptor<PilgrimagePlan>(predicate: #Predicate { $0.id == planID })
            descriptor.includePendingChanges = false
            guard try context.fetchCount(descriptor) > 0 else { throw PilgrimageImportError.targetUnavailable }
        }
        let original = plan.spots
        let unique = try uniqueSpots(selection, excluding: Set(original.compactMap(\.anitabiSourceKey)))
        // A race with another import can make every selected spot an existing one.
        guard !unique.spots.isEmpty else {
            return ImportSaveResult(addedSpotCount: 0, skippedDuplicateCount: unique.skipped)
        }
        let spots = unique.spots.map(copySpot)
        for spot in spots { context.insert(spot) }
        plan.spots.append(contentsOf: spots)
        do { try persist(context) } catch {
            plan.spots = original
            for spot in spots { context.delete(spot) }
            throw error
        }
        return ImportSaveResult(addedSpotCount: spots.count, skippedDuplicateCount: unique.skipped)
    }

    private func uniqueSpots(_ candidates: [PilgrimageSpot], excluding existing: Set<AnitabiSourceKey>) throws
        -> (spots: [PilgrimageSpot], skipped: Int) {
        guard !candidates.isEmpty else { throw PilgrimageImportError.noSelection }
        var seen = existing
        var spots: [PilgrimageSpot] = []
        for spot in candidates {
            guard SpotCoordinate(latitude: spot.latitude, longitude: spot.longitude).isValid else {
                throw PilgrimageImportError.noValidSpots
            }
            guard let source = spot.anitabiSourceKey, spot.visitLogs.isEmpty else {
                throw PilgrimageImportError.invalidSource
            }
            if seen.insert(source).inserted { spots.append(spot) }
        }
        return (spots, candidates.count - spots.count)
    }

    private func copySpot(_ spot: PilgrimageSpot) -> PilgrimageSpot {
        let copy = PilgrimageSpot(name: spot.name, address: spot.address, latitude: spot.latitude,
            longitude: spot.longitude, imageURL: spot.imageURL,
            anitabiBangumiID: spot.anitabiBangumiID, anitabiPointID: spot.anitabiPointID,
            sourceAnimeTitle: spot.sourceAnimeTitle)
        copy.anitabiOrigin = spot.anitabiOrigin
        copy.anitabiOriginURL = spot.anitabiOriginURL
        return copy
    }
}
