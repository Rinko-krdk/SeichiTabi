import Foundation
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
        let routeData = plan.routePlanningData
        if let id = spot.routePlanningID, var settings = try plan.readRoutePlanningSettings(),
           settings.start?.spotID == id || settings.finish?.spotID == id || settings.spatial?.spotIDs.contains(id) == true {
            if settings.start?.spotID == id { settings.start = nil }
            if settings.finish?.spotID == id { settings.finish = nil }
            settings.spatial?.remove(id)
            plan.routePlanningData = settings.isEmpty ? nil : try JSONEncoder().encode(settings)
        }
        plan.spots.removeAll { $0 === spot }
        context.delete(spot)
        do {
            try persist(context)
        } catch {
            plan.routePlanningData = routeData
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
