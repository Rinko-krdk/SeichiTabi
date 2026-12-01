import SwiftData

@MainActor
func saveField<Model: PersistentModel, Value: Equatable>(
    on model: Model,
    at keyPath: ReferenceWritableKeyPath<Model, Value>,
    value: Value,
    in context: ModelContext,
    persist: (ModelContext) throws -> Void
) throws {
    let original = model[keyPath: keyPath]
    guard original != value else { return }
    model[keyPath: keyPath] = value
    do {
        try persist(context)
    } catch {
        model[keyPath: keyPath] = original
        throw error
    }
}
