import SwiftData

@MainActor
struct PilgrimageDeleteService {
    private let persist: (ModelContext) throws -> Void

    init(persist: @escaping (ModelContext) throws -> Void = { try $0.save() }) {
        self.persist = persist
    }

    func delete(_ plan: PilgrimagePlan, in context: ModelContext) throws {
        let spots = plan.spots
        let logs = spots.map { $0.visitLogs }
        context.delete(plan)
        do {
            try persist(context)
        } catch {
            context.insert(plan)
            restore(spots, logs: logs, in: context)
            plan.spots = spots
            throw error
        }
    }

    func delete(_ spot: PilgrimageSpot, from plan: PilgrimagePlan, in context: ModelContext) throws {
        let spots = plan.spots
        let logs = spot.visitLogs
        plan.spots.removeAll { $0 === spot }
        context.delete(spot)
        do {
            try persist(context)
        } catch {
            restore([spot], logs: [logs], in: context)
            plan.spots = spots
            throw error
        }
    }

    private func restore(_ spots: [PilgrimageSpot], logs: [[VisitLog]], in context: ModelContext) {
        for (spot, visits) in zip(spots, logs) {
            context.insert(spot)
            for log in visits {
                context.insert(log)
                log.spot = spot
            }
            spot.visitLogs = visits
        }
    }
}
