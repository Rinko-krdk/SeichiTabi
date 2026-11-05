import SwiftUI
import SwiftData

struct EditPlanView: View {
    let plan: PilgrimagePlan
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PlanDraft
    @State private var saveError: String?
    @State private var didSave = false

    init(plan: PilgrimagePlan) {
        self.plan = plan
        _draft = State(initialValue: PlanDraft(plan: plan))
    }

    var body: some View {
        NavigationStack {
            Form {
                PlanFormFields(draft: $draft)
                Section {
                    Button("Save", action: save)
                        .disabled(!draft.isValid || didSave)
                }
            }
            .navigationTitle("Edit Plan")
            .operationError("Couldn't Save Plan", message: $saveError)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func save() {
        guard draft.isValid, !didSave else { return }
        do {
            try PlanSaveService().update(plan, with: draft, in: modelContext)
            didSave = true
            dismiss()
        } catch {
            saveError = "Your plan couldn't be saved. Your entries are still here. Please try again.\n\(error.localizedDescription)"
        }
    }
}
