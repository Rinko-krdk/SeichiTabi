import SwiftUI

struct GuideFormFields: View {
    @Binding var draft: GuideDraft
    var showsValidation = false

    var body: some View {
        Section("Guide") {
            TextField("Name", text: $draft.name)
            if showsValidation && draft.trimmedName.isEmpty {
                Text("Guide name is required.").font(.caption).foregroundStyle(.red)
            }
        }
        Section("Note") {
            TextField("Optional note", text: $draft.note, axis: .vertical)
        }
    }
}
