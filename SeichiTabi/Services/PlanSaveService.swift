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
