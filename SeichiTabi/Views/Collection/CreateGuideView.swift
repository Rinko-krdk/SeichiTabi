import SwiftUI
import SwiftData

struct CreateGuideView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var draft = GuideDraft()
    @State private var saveError: String?
    @State private var didSave = false

    private var canSave: Bool { draft.isValid && !didSave }

    var body: some View {
        NavigationStack {
            Form {
                GuideFormFields(draft: $draft)
                Section {
                    Button("Create Guide", action: save)
                        .disabled(!canSave)
                } footer: {
                    Text("Create a guide, then add places from Atlas or add a custom place.")
                }
            }
            .navigationTitle("New Guide")
            .operationError("Couldn't Create Guide", message: $saveError)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func save() {
        guard canSave else { return }
        do {
            try GuideService().create(name: draft.name, note: draft.note, in: modelContext)
            didSave = true
            dismiss()
        } catch {
            saveError = "Your guide couldn't be created. Your entries are still here. Please try again.\n\(error.localizedDescription)"
        }
    }
}
