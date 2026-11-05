import Foundation
import SwiftData

@MainActor
struct VisitLogSaveService {
    private let persist: (ModelContext) throws -> Void

    init(persist: @escaping (ModelContext) throws -> Void = { try $0.save() }) {
        self.persist = persist
    }

    func save(
        for spot: PilgrimageSpot,
        date: Date,
        notes: String,
        in context: ModelContext,
        photo: VisitPhotoDraft? = nil
    ) throws {
        let wasVisited = spot.isVisited
        let log = VisitLog(date: date, notes: notes, spot: spot)
        log.photoData = photo?.photoData
        log.referencePhotoData = photo?.referencePhotoData
        log.sourceAnimeTitleSnapshot = photo?.sourceAnimeTitle
        context.insert(log)
        // SwiftData can infer the inverse; don't append the same log twice.
        if !spot.visitLogs.contains(where: { $0 === log }) {
            spot.visitLogs.append(log)
        }
        spot.isVisited = true

        do {
            try persist(context)
        } catch {
            // Restore only this operation, preserving unrelated pending edits.
            spot.visitLogs.removeAll { $0 === log }
            spot.isVisited = wasVisited
            context.delete(log)
            throw error
        }
    }
}

// Value snapshot taken when a camera capture or library selection is confirmed.
// Keeping it separate from the live spot prevents later reference edits changing history.
struct VisitPhotoDraft {
    var photoData: Data
    var referencePhotoData: Data?
    var sourceAnimeTitle: String?
}
