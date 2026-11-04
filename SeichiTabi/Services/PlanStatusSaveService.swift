import SwiftData

@MainActor
struct PlanStatusSaveService {
    private let persist: (ModelContext) throws -> Void

    init(persist: @escaping (ModelContext) throws -> Void = { try $0.save() }) {
        self.persist = persist
    }

    func save(_ status: PlanStatus, for plan: PilgrimagePlan, in context: ModelContext) throws {
        let wasCompleted = plan.isCompleted
        let hadStarted = plan.hasStarted
        plan.status = status
        do {
            try persist(context)
        } catch {
            plan.isCompleted = wasCompleted
            plan.hasStarted = hadStarted
            throw error
        }
    }
}
