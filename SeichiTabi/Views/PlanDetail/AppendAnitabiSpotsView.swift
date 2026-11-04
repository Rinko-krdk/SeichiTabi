import SwiftUI
import SwiftData

struct AppendAnitabiSpotsView: View {
    let plan: PilgrimagePlan
    let onSaved: (ImportSaveResult) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var viewModel = ImportPlanViewModel()
    @State private var saveError: String?
    @State private var didSave = false

    private var targetAvailable: Bool { plan.modelContext === modelContext && !plan.isDeleted }
    private var existingSources: Set<AnitabiSourceKey> {
        targetAvailable ? Set(plan.spots.compactMap(\.anitabiSourceKey)) : []
    }

    var body: some View {
        NavigationStack {
            Form {
                if targetAvailable {
                    Section("Add to Plan") { Text(plan.animeTitle) }
                    AnitabiImportPicker(viewModel: viewModel, existingSources: existingSources)
                    Section {
                        Button("Add Selected Spots") { save() }
                            .disabled(didSave || viewModel.isLoading || viewModel.selectedSpots(excluding: existingSources).isEmpty)
                    } footer: {
                        Text("Existing spots are kept unchanged. Older imports without source information cannot be recognized automatically.")
                    }
                } else {
                    Text("This plan is no longer available. Nothing will be imported.")
                }
            }
            .navigationTitle("Import Spots")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .operationError("Couldn't Import Spots", message: $saveError)
            .onDisappear { viewModel.cancelImport() }
        }
    }

    private func save() {
        guard !didSave, !viewModel.isLoading else { return }
        do {
            // Recheck against the current graph inside the service, even after preview selection.
            let result = try ImportedPlanSaveService().append(viewModel.selectedSpots(), to: plan, in: modelContext)
            didSave = true
            onSaved(result)
            dismiss()
        } catch {
            saveError = "Your selection is still here. Please try again.\n\(error.localizedDescription)"
        }
    }
}
