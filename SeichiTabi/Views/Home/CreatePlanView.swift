import SwiftUI
import SwiftData

struct CreatePlanView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var planName = ""
    @State private var destination = ""
    @State private var note = ""
    @State private var date = Date()
    @State private var importViewModel = ImportPlanViewModel()
    @State private var saveError: String?
    @State private var didSave = false

    private var trimmedName: String { planName.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedDestination: String { destination.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !trimmedName.isEmpty && !trimmedDestination.isEmpty && !didSave }

    var body: some View {
        NavigationStack {
            Form {
                Section("Plan") { TextField("Plan Name", text: $planName) }
                Section("Destination") { TextField("Destination", text: $destination) }
                Section("Note") { TextField("Note", text: $note) }
                Section("Date") { DatePicker("Trip Date", selection: $date, displayedComponents: .date) }

                AnitabiImportPicker(viewModel: importViewModel)
                if importViewModel.importedPlan != nil {
                    Section {
                        Button("Create Plan with Selected Spots") { saveImport() }
                            .disabled(!canSave || importViewModel.isLoading || importViewModel.selectedSpots().isEmpty)
                        if trimmedName.isEmpty || trimmedDestination.isEmpty {
                            Text("Enter a plan name and destination to continue.").foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Button("Create Empty Plan") {
                        let plan = makeDraft()
                        modelContext.insert(plan)
                        didSave = true
                        dismiss()
                    }
                    .disabled(!canSave || importViewModel.isLoading)
                } footer: {
                    Text("Create an empty plan to add spots manually or import works later. A plan can include multiple works.")
                }
            }
            .navigationTitle("New Pilgrimage")
            .operationError("Couldn't Save Imported Plan", message: $saveError)
            .onDisappear { importViewModel.cancelImport() }
            .onChange(of: importViewModel.importedPlan?.id) {
                guard let imported = importViewModel.importedPlan else { return }
                if trimmedName.isEmpty { planName = imported.animeTitle }
                if trimmedDestination.isEmpty { destination = imported.destination }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func makeDraft() -> PilgrimagePlan {
        PilgrimagePlan(animeTitle: trimmedName, destination: trimmedDestination, date: date, note: note)
    }

    private func saveImport() {
        guard canSave, !importViewModel.isLoading, let imported = importViewModel.importedPlan else { return }
        let draft = makeDraft()
        draft.coverImageURL = imported.coverImageURL
        do {
            try ImportedPlanSaveService().save(draft, selecting: importViewModel.selectedSpots(), in: modelContext)
            didSave = true
            dismiss()
        } catch {
            saveError = "Your entries and selection are still here. Please try again.\n\(error.localizedDescription)"
        }
    }
}
