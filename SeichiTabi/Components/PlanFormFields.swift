import SwiftUI

struct PlanFormFields: View {
    @Binding var draft: PlanDraft

    var body: some View {
        Section("Plan") { TextField("Plan Name", text: $draft.name) }
        Section("Destination") { TextField("Destination", text: $draft.destination) }
        Section("Note") { TextField("Note", text: $draft.note, axis: .vertical) }
        Section("Date") { DatePicker("Trip Date", selection: $draft.date, displayedComponents: .date) }
    }
}
