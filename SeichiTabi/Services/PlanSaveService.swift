import Foundation
import SwiftData

struct PlanDraft {
    var name: String = ""
    var destination: String = ""
    var date: Date = .now
    var note: String = ""

    init(name: String = "", destination: String = "", date: Date = .now, note: String = "") {
        self.name = name
        self.destination = destination
        self.date = date
        self.note = note
    }

    init(plan: PilgrimagePlan) {
        self.init(name: plan.animeTitle, destination: plan.destination, date: plan.date, note: plan.note ?? "")
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedDestination: String { destination.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isValid: Bool { !trimmedName.isEmpty && !trimmedDestination.isEmpty }
}

enum PlanSaveError: LocalizedError {
    case invalidFields, targetUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidFields: return "Enter a plan name and destination."
        case .targetUnavailable: return "This plan is no longer available. Close the editor and try again."
        }
    }
}

enum PlanEdit {
    case name(String)
    case destination(String)
    case date(Date)
    case note(String)
}

@MainActor
struct PlanSaveService {
    private let persist: (ModelContext) throws -> Void
    init(persist: @escaping (ModelContext) throws -> Void = { try $0.save() }) { self.persist = persist }

    @discardableResult
    func create(_ draft: PlanDraft, in context: ModelContext) throws -> PilgrimagePlan {
        guard draft.isValid else { throw PlanSaveError.invalidFields }
        let plan = PilgrimagePlan(animeTitle: draft.trimmedName, destination: draft.trimmedDestination,
                                 date: draft.date, note: draft.note)
        context.insert(plan)
        do { try persist(context) } catch {
            context.delete(plan)
            throw error
        }
        return plan
    }

    func update(_ plan: PilgrimagePlan, with draft: PlanDraft, in context: ModelContext) throws {
        guard draft.isValid else { throw PlanSaveError.invalidFields }
        try requireAvailable(plan, in: context)
        let original = (plan.animeTitle, plan.destination, plan.date, plan.note)
        plan.animeTitle = draft.trimmedName
        plan.destination = draft.trimmedDestination
        plan.date = draft.date
        plan.note = draft.note
        do { try persist(context) } catch {
            (plan.animeTitle, plan.destination, plan.date, plan.note) = original
            throw error
        }
    }

    func update(_ plan: PilgrimagePlan, change: PlanEdit, in context: ModelContext) throws {
        try requireAvailable(plan, in: context)
        switch change {
        case .name(let name):
            let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { throw PlanSaveError.invalidFields }
            try saveField(on: plan, at: \.animeTitle, value: value, in: context, persist: persist)
        case .destination(let destination):
            let value = destination.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { throw PlanSaveError.invalidFields }
            try saveField(on: plan, at: \.destination, value: value, in: context, persist: persist)
        case .date(let date):
            try saveField(on: plan, at: \.date, value: date, in: context, persist: persist)
        case .note(let note):
            guard note != (plan.note ?? "") else { return }
            try saveField(on: plan, at: \.note, value: note, in: context, persist: persist)
        }
    }

    func saveRouteSettings(_ draft: RoutePlanningDraft, for plan: PilgrimagePlan,
                           spotsByID: [UUID: PilgrimageSpot], in context: ModelContext) throws {
        let saved = try plan.readRoutePlanningSettings() ?? RoutePlanningSettings()
        try saveRouteSettings(draft.updatingSettings(saved), replacing: saved,
                              for: plan, spotsByID: spotsByID, in: context)
    }

    func saveSpatialRoute(_ arrangement: SpatialRouteArrangement, start: RoutePlanningSettings.Location?,
                          finish: RoutePlanningSettings.Location?, for plan: PilgrimagePlan,
                          spotsByID: [UUID: PilgrimageSpot], in context: ModelContext) throws {
        let saved = try plan.readRoutePlanningSettings() ?? RoutePlanningSettings()
        var updated = saved
        updated.spatial = arrangement
        updated.start = start
        updated.finish = finish
        try saveRouteSettings(updated, replacing: saved, for: plan, spotsByID: spotsByID, in: context)
    }

    private func saveRouteSettings(_ updated: RoutePlanningSettings, replacing saved: RoutePlanningSettings,
                                   for plan: PilgrimagePlan, spotsByID: [UUID: PilgrimageSpot],
                                   in context: ModelContext) throws {
        guard saved != updated else { return }
        try requireAvailable(plan, in: context)
        guard updated.isValid else { throw PlanSaveError.invalidFields }

        // Legacy spots receive a portable ID when first included in a saved route.
        var newIDs: [(spot: PilgrimageSpot, id: UUID)] = []
        let endpointIDs = [updated.start?.spotID, updated.finish?.spotID].compactMap { $0 }
        let referencedIDs = Set(endpointIDs + (updated.spatial?.spotIDs ?? []))
        for id in referencedIDs {
            if plan.spots.contains(where: { $0.routePlanningID == id && !$0.isDeleted }) { continue }
            guard let spot = spotsByID[id], spot.routePlanningID == nil, !spot.isDeleted,
                  plan.spots.contains(where: { $0 === spot }) else { throw PlanSaveError.targetUnavailable }
            guard !newIDs.contains(where: { $0.spot === spot }) else { throw PlanSaveError.invalidFields }
            newIDs.append((spot, id))
        }

        let data = updated.isEmpty ? nil : try JSONEncoder().encode(updated)
        for (spot, id) in newIDs { spot.routePlanningID = id }
        do {
            try saveField(on: plan, at: \.routePlanningData, value: data, in: context, persist: persist)
        } catch {
            for (spot, _) in newIDs { spot.routePlanningID = nil }
            throw error
        }
    }

    private func requireAvailable(_ plan: PilgrimagePlan, in context: ModelContext) throws {
        guard plan.modelContext === context, !plan.isDeleted else { throw PlanSaveError.targetUnavailable }
        if !context.insertedModelsArray.contains(where: { $0 === plan }) {
            let id = plan.id
            var query = FetchDescriptor<PilgrimagePlan>(predicate: #Predicate { $0.id == id })
            query.includePendingChanges = false
            guard try context.fetchCount(query) > 0 else { throw PlanSaveError.targetUnavailable }
        }
    }
}
