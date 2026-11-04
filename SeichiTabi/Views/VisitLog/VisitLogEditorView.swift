import SwiftUI
import SwiftData

struct VisitLogEditorView: View {
    let spot: PilgrimageSpot

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var visitDate = Date()
    @State private var notes = ""
    @State private var rating = 3
    @State private var saveError: String?
    @State private var didSave = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Spot") {
                    Text(spot.name)
                    Text(spot.address)
                }

                Section("Visit") {
                    DatePicker("Visit Date", selection: $visitDate, displayedComponents: .date)

                    Picker("Rating", selection: $rating) {
                        ForEach(1...5, id: \.self) { value in
                            Text("\(value)").tag(value)
                        }
                    }

                    TextField("Notes", text: $notes, axis: .vertical)
                }

                Section {
                    Button("Save", action: save)
                        .disabled(didSave)
                }
            }
            .navigationTitle("Add Visit Log")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        dismiss()
                    }
                }
            }
            .alert("Couldn't Save Visit", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) { saveError = nil }
            } message: {
                Text(saveError ?? "Please try again.")
            }
        }
    }

    private func save() {
        guard !didSave else { return }
        do {
            try VisitLogSaveService().save(
                for: spot, date: visitDate, notes: notes, rating: rating, in: modelContext
            )
            didSave = true
            dismiss()
        } catch {
            saveError = "Your visit wasn't saved. Your entries are still here. Please try again.\n\(error.localizedDescription)"
        }
    }
}
