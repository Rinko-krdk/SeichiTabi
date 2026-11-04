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
        rating: Int,
        in context: ModelContext
    ) throws {
        let wasVisited = spot.isVisited
        let log = VisitLog(date: date, notes: notes, rating: rating, spot: spot)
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
