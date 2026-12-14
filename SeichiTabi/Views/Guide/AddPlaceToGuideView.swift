import SwiftUI
import SwiftData

struct AddPlaceToGuideView: View {
    let place: SavedPlace

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Guide.name) private var guides: [Guide]
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if guides.isEmpty {
                    ContentUnavailableView(
                        "No Guides",
                        systemImage: "map",
                        description: Text("Create a guide in Collection first.")
                    )
                }
                ForEach(guides) { guide in
                    Button {
                        add(to: guide)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(guide.name)
                                Text("\(guide.entries.count) places")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if guide.entries.contains(where: { $0.place.id == place.id }) {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("Add to Guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .alert("Couldn't Add Place", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "Please try again.")
            }
        }
    }

    private func add(to guide: Guide) {
        do {
            try GuideService().add(place, to: guide, in: modelContext)
            dismiss()
        } catch {
            errorMessage = "The place couldn't be added. Please try again.\n\(error.localizedDescription)"
        }
    }
}
