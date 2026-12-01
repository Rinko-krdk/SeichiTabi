import SwiftUI
import SwiftData

struct EditPlanView: View {
    private enum Field: CaseIterable { case name, destination, note, date }

    let plan: PilgrimagePlan
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PlanDraft
    @State private var autosave = EditorAutosave<Field>()
    @State private var confirmsDiscard = false

    init(plan: PilgrimagePlan) {
        self.plan = plan
        _draft = State(initialValue: PlanDraft(plan: plan))
    }

    var body: some View {
        NavigationStack {
            Form {
                PlanFormFields(draft: Binding(get: { draft }, set: updateDraft), showsValidation: true)
            }
            .safeAreaInset(edge: .bottom) {
                EditorSaveFeedback(message: autosave.errorMessage, retry: autosave.retryFailures)
            }
            .navigationTitle("Edit Plan")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", action: close) }
            }
            .alert("Leave with unsaved changes?", isPresented: $confirmsDiscard) {
                Button("Keep Editing", role: .cancel) {}
                Button("Discard Unsaved Changes", role: .destructive, action: finish)
            } message: {
                Text("Your saved changes will be kept.")
            }
        }
        .interactiveDismissDisabled()
    }

    private func updateDraft(_ updated: PlanDraft) {
        let previous = draft
        draft = updated
        if updated.name != previous.name {
            stage(.name, change: updated.trimmedName.isEmpty ? nil : .name(updated.name))
        }
        if updated.destination != previous.destination {
            stage(.destination, change: updated.trimmedDestination.isEmpty ? nil : .destination(updated.destination))
        }
        if updated.note != previous.note {
            stage(.note, change: .note(updated.note))
        }
        if updated.date != previous.date {
            stage(.date, change: .date(updated.date))
        }
    }

    private func stage(_ field: Field, change: PlanEdit?) {
        let save: (() throws -> Void)? = change.map { change in
            { [plan, context = modelContext] in
                try PlanSaveService().update(plan, change: change, in: context)
            }
        }
        autosave.stage(field, timing: field == .date ? .immediate : .afterTyping, save: save)
    }

    private func close() {
        autosave.flush()
        if autosave.hasUnsavedChanges { confirmsDiscard = true }
        else { finish() }
    }

    private func finish() {
        autosave.finish()
        dismiss()
    }
}
