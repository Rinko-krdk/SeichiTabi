import Foundation
import SwiftData

struct SpotDraft {
    var name: String
    var address: String
    var coordinate: SpotCoordinate
    var isFavorite: Bool
    var isVisited: Bool
    var photoData: Data? = nil
    var anitabiSource: AnitabiSpotSource? = nil
}

enum SpotSaveError: LocalizedError, Equatable {
    case invalidFields
    case targetUnavailable
    case spotUnavailable
    case duplicateSource

    var errorDescription: String? {
        switch self {
        case .invalidFields: return "Enter a name and valid latitude (−90…90) and longitude (−180…180)."
        case .targetUnavailable: return "This plan is no longer available."
        case .spotUnavailable: return "This spot is no longer available. Close the editor and try again."
        case .duplicateSource: return "This Anitabi spot is already in this plan."
        }
    }
}

enum SpotEdit {
    case name(String)
    case address(String)
    case coordinate(SpotCoordinate)
    case favorite(Bool)
    case visited(Bool)
    case photo(Data?)
}

@MainActor
struct SpotSaveService {
    private let persist: (ModelContext) throws -> Void
    init(persist: @escaping (ModelContext) throws -> Void = { try $0.save() }) { self.persist = persist }

    func add(_ draft: SpotDraft, to plan: PilgrimagePlan, in context: ModelContext) throws {
        try validate(draft)
        guard plan.modelContext === context, !plan.isDeleted else { throw SpotSaveError.targetUnavailable }
        if !context.insertedModelsArray.contains(where: { $0 === plan }) {
            let id = plan.id
            var query = FetchDescriptor<PilgrimagePlan>(predicate: #Predicate { $0.id == id })
            query.includePendingChanges = false
            guard try context.fetchCount(query) > 0 else { throw SpotSaveError.targetUnavailable }
        }
        let original = plan.spots
        let source = draft.anitabiSource
        if let source, original.contains(where: { $0.anitabiSourceKey == source.key }) {
            throw SpotSaveError.duplicateSource
        }
        let spot = PilgrimageSpot(name: draft.name, address: draft.address,
                                  latitude: draft.coordinate.latitude, longitude: draft.coordinate.longitude,
                                  isFavorite: draft.isFavorite, isVisited: draft.isVisited,
                                  imageURL: source?.imageURL?.absoluteString, anitabiBangumiID: source?.key.bangumiID,
                                  anitabiPointID: source?.key.pointID, sourceAnimeTitle: source?.workTitle)
        spot.anitabiOrigin = source?.origin
        spot.anitabiOriginURL = source?.originURL?.absoluteString
        spot.photoData = draft.photoData
        context.insert(spot)
        plan.spots.append(spot)
        do { try persist(context) } catch {
            plan.spots = original
            context.delete(spot)
            throw error
        }
    }

    func update(_ spot: PilgrimageSpot, with draft: SpotDraft, in context: ModelContext) throws {
        try validate(draft)
        let original = SpotDraft(name: spot.name, address: spot.address,
                                 coordinate: SpotCoordinate(latitude: spot.latitude, longitude: spot.longitude),
                                 isFavorite: spot.isFavorite, isVisited: spot.isVisited, photoData: spot.photoData)
        apply(draft, to: spot)
        do { try persist(context) } catch {
            apply(original, to: spot)
            throw error
        }
    }

    func update(_ spot: PilgrimageSpot, change: SpotEdit, in context: ModelContext) throws {
        try requireAvailable(spot, in: context)
        switch change {
        case .name(let name):
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw SpotSaveError.invalidFields
            }
            try saveField(on: spot, at: \.name, value: name, in: context, persist: persist)
        case .address(let address):
            try saveField(on: spot, at: \.address, value: address, in: context, persist: persist)
        case .coordinate(let coordinate):
            try saveCoordinate(coordinate, for: spot, in: context)
        case .favorite(let isFavorite):
            try saveField(on: spot, at: \.isFavorite, value: isFavorite, in: context, persist: persist)
        case .visited(let isVisited):
            try saveField(on: spot, at: \.isVisited, value: isVisited, in: context, persist: persist)
        case .photo(let data):
            try saveField(on: spot, at: \.photoData, value: data, in: context, persist: persist)
        }
    }

    private func requireAvailable(_ spot: PilgrimageSpot, in context: ModelContext) throws {
        guard spot.modelContext === context, !spot.isDeleted else { throw SpotSaveError.spotUnavailable }
        if !context.insertedModelsArray.contains(where: { $0 === spot }) {
            let id = spot.persistentModelID
            var query = FetchDescriptor<PilgrimageSpot>(predicate: #Predicate { $0.persistentModelID == id })
            query.includePendingChanges = false
            guard try context.fetchCount(query) > 0 else { throw SpotSaveError.spotUnavailable }
        }
    }

    private func saveCoordinate(_ coordinate: SpotCoordinate, for spot: PilgrimageSpot, in context: ModelContext) throws {
        guard coordinate.isValid else { throw SpotSaveError.invalidFields }
        let original = SpotCoordinate(latitude: spot.latitude, longitude: spot.longitude)
        guard coordinate != original else { return }
        (spot.latitude, spot.longitude) = (coordinate.latitude, coordinate.longitude)
        do {
            try persist(context)
        } catch {
            (spot.latitude, spot.longitude) = (original.latitude, original.longitude)
            throw error
        }
    }

    private func validate(_ draft: SpotDraft) throws {
        guard !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              draft.coordinate.isValid else { throw SpotSaveError.invalidFields }
    }

    private func apply(_ draft: SpotDraft, to spot: PilgrimageSpot) {
        spot.photoData = draft.photoData
        spot.name = draft.name
        spot.address = draft.address
        spot.latitude = draft.coordinate.latitude
        spot.longitude = draft.coordinate.longitude
        spot.isFavorite = draft.isFavorite
        spot.isVisited = draft.isVisited
    }
}
