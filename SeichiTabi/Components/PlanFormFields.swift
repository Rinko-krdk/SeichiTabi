import SwiftUI

struct PlanFormFields: View {
    @Binding var draft: PlanDraft
    var showsValidation = false

    var body: some View {
        Section("Plan") {
            TextField("Plan Name", text: $draft.name)
            if showsValidation && draft.trimmedName.isEmpty {
                Text("Plan name is required.").font(.caption).foregroundStyle(.red)
            }
        }
        Section("Destination") {
            TextField("Destination", text: $draft.destination)
            if showsValidation && draft.trimmedDestination.isEmpty {
                Text("Destination is required.").font(.caption).foregroundStyle(.red)
            }
        }
        Section("Note") { TextField("Note", text: $draft.note, axis: .vertical) }
        Section("Date") { DatePicker("Trip Date", selection: $draft.date, displayedComponents: .date) }
    }
}
