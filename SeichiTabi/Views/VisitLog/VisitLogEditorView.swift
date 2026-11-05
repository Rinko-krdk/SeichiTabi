import SwiftUI
import SwiftData

struct VisitLogEditorView: View {
    let spot: PilgrimageSpot

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var visitDate = Date()
    @State private var notes = ""
    @State private var saveError: String?
    @State private var didSave = false
    @State private var photo: VisitPhotoDraft?
    @State private var isLoadingPhoto = false

    private var photoBinding: Binding<Data?> {
        Binding(get: { photo?.photoData }, set: { data in
            photo = data.map { VisitPhotoDraft(photoData: $0, referencePhotoData: spot.referencePhotoData,
                                               sourceAnimeTitle: spot.sourceAnimeTitle) }
        })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Spot") {
                    Text(spot.name)
                    Text(spot.address)
                }

                Section("Visit") {
                    DatePicker("Visit Date", selection: $visitDate, displayedComponents: .date)

                    TextField("Notes", text: $notes, axis: .vertical)
                }

                Section("Reference & Visit Photo") {
                    if let data = photo != nil ? photo?.referencePhotoData : spot.referencePhotoData, let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 140)
                            .accessibilityLabel("Saved camera reference")
                    } else {
                        Text("No saved reference. You can still choose a photo, or add a camera reference in the spot editor.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if let photo, let image = UIImage(data: photo.photoData) {
                        Text("Visit photo").font(.caption).foregroundStyle(.secondary)
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 220)
                            .accessibilityLabel("Visit photo for comparison")
                        if photo.referencePhotoData != nil {
                            Text("Compare the reference above with your photo. Take another photo and replace it if you'd like a different angle.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Label("Open the iPhone Camera from Control Center or the Home Screen. Take a photo, return here, then choose it below.", systemImage: "camera")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                SpotPhotoPicker(photoData: photoBinding, isLoading: $isLoadingPhoto, title: "Visit Photo")

                Section {
                    Button("Save", action: save)
                        .disabled(didSave || isLoadingPhoto)
                }
            }
            .interactiveDismissDisabled(isLoadingPhoto)
            .navigationTitle("Add Visit Log")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) {
                        dismiss()
                    }
                    .disabled(isLoadingPhoto)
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
                for: spot, date: visitDate, notes: notes, in: modelContext, photo: photo
            )
            didSave = true
            dismiss()
        } catch {
            saveError = "Your visit wasn't saved. Your entries are still here. Please try again.\n\(error.localizedDescription)"
        }
    }
}
