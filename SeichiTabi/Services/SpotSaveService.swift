import Foundation
import SwiftData

struct SpotDraft {
    var name: String
    var address: String
    var coordinate: SpotCoordinate
    var isFavorite: Bool
    var isVisited: Bool
    var note: String? = nil
    var photoData: Data? = nil
    var referencePhotoData: Data? = nil
}

enum SpotSaveError: LocalizedError {
    case invalidFields
    var errorDescription: String? { "Enter a name and valid latitude (−90…90) and longitude (−180…180)." }
}

@MainActor
struct SpotSaveService {
    private let persist: (ModelContext) throws -> Void
    init(persist: @escaping (ModelContext) throws -> Void = { try $0.save() }) { self.persist = persist }

    func add(_ draft: SpotDraft, to plan: PilgrimagePlan, in context: ModelContext) throws {
        try validate(draft)
        let original = plan.spots
        let spot = PilgrimageSpot(name: draft.name, address: draft.address,
                                  latitude: draft.coordinate.latitude, longitude: draft.coordinate.longitude,
                                  isFavorite: draft.isFavorite, isVisited: draft.isVisited)
        spot.note = draft.note
        spot.photoData = draft.photoData
        spot.referencePhotoData = draft.referencePhotoData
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
                                 isFavorite: spot.isFavorite, isVisited: spot.isVisited, note: spot.note, photoData: spot.photoData, referencePhotoData: spot.referencePhotoData)
        apply(draft, to: spot)
        do { try persist(context) } catch {
            apply(original, to: spot)
            throw error
        }
    }

    private func validate(_ draft: SpotDraft) throws {
        guard !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              draft.coordinate.isValid else { throw SpotSaveError.invalidFields }
    }

    private func apply(_ draft: SpotDraft, to spot: PilgrimageSpot) {
        spot.photoData = draft.photoData
        spot.referencePhotoData = draft.referencePhotoData
        spot.name = draft.name
        spot.address = draft.address
        spot.note = draft.note
        spot.latitude = draft.coordinate.latitude
        spot.longitude = draft.coordinate.longitude
        spot.isFavorite = draft.isFavorite
        spot.isVisited = draft.isVisited
    }
}
