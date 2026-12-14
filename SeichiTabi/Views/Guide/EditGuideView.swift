import SwiftUI
import SwiftData

struct EditGuideView: View {
    private enum Field: CaseIterable { case name, note }

    let guide: Guide
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var draft: GuideDraft
    @State private var autosave = EditorAutosave<Field>()
    @State private var confirmsDiscard = false

    init(guide: Guide) {
        self.guide = guide
        _draft = State(initialValue: GuideDraft(guide: guide))
    }

    var body: some View {
        NavigationStack {
            Form {
                GuideFormFields(draft: Binding(get: { draft }, set: updateDraft), showsValidation: true)
            }
            .safeAreaInset(edge: .bottom) {
                EditorSaveFeedback(message: autosave.errorMessage, retry: autosave.retryFailures)
            }
            .navigationTitle("Edit Guide")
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

    private func updateDraft(_ updated: GuideDraft) {
        let previous = draft
        draft = updated
        if updated.name != previous.name {
            stage(.name, change: updated.trimmedName.isEmpty ? nil : .name(updated.name))
        }
        if updated.note != previous.note {
            stage(.note, change: .note(updated.note))
        }
    }

    private func stage(_ field: Field, change: GuideEdit?) {
        let save: (() throws -> Void)? = change.map { change in
            { [guide, context = modelContext] in
                try GuideService().update(guide, change: change, in: context)
            }
        }
        autosave.stage(field, timing: .afterTyping, save: save)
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
