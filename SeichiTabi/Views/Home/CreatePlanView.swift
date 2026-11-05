import SwiftUI
import SwiftData

struct CreatePlanView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var planName = ""
    @State private var destination = ""
    @State private var note = ""
    @State private var date = Date()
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

                Section {
                    Button("Create Plan") {
                        let plan = makeDraft()
                        modelContext.insert(plan)
                        didSave = true
                        dismiss()
                    }
                    .disabled(!canSave)
                } footer: {
                    Text("Create a plan, then add spots using the map or coordinates.")
                }
            }
            .navigationTitle("New Pilgrimage")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func makeDraft() -> PilgrimagePlan {
        PilgrimagePlan(animeTitle: trimmedName, destination: trimmedDestination, date: date, note: note)
    }

}
