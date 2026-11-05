import SwiftUI
import SwiftData

struct CreatePlanView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var draft = PlanDraft()
    @State private var saveError: String?
    @State private var didSave = false

    private var canSave: Bool { draft.isValid && !didSave }

    var body: some View {
        NavigationStack {
            Form {
                PlanFormFields(draft: $draft)

                Section {
                    Button("Create Plan", action: save)
                        .disabled(!canSave)
                } footer: {
                    Text("Create a plan, then add spots using the map or coordinates.")
                }
            }
            .navigationTitle("New Pilgrimage")
            .operationError("Couldn't Create Plan", message: $saveError)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func save() {
        guard canSave else { return }
        do {
            try PlanSaveService().create(draft, in: modelContext)
            didSave = true
            dismiss()
        } catch {
            saveError = "Your plan couldn't be created. Your entries are still here. Please try again.\n\(error.localizedDescription)"
        }
    }

}
