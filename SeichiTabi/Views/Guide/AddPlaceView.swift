import SwiftUI
import SwiftData

struct AddPlaceView: View {
    let guide: Guide?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var saveError: String?
    @State private var name = ""
    @State private var address = ""
    @State private var note = ""
    @State private var latitude = ""
    @State private var longitude = ""
    @State private var isFavorite = false
    @State private var photoData: Data?
    @State private var isLoadingPhoto = false
    @State private var mapsImport = AppleMapsImportState()
    @State private var suggestedAddress: String?

    init(guide: Guide? = nil) {
        self.guide = guide
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && coordinate != nil
    }

    private var coordinate: SpotCoordinate? {
        SpotCoordinate.from(latitude: latitude, longitude: longitude)
    }

    var body: some View {
        Form {
            AppleMapsImportSection(state: mapsImport, onPlaceImported: applyImportedPlace)

            Section("Place") {
                TextField("Name", text: $name)
                TextField("Address", text: $address)
                Button {
                    isFavorite.toggle()
                } label: {
                    HStack {
                        Text("Favorite")
                        Spacer()
                        Image(systemName: isFavorite ? "star.fill" : "star")
                            .foregroundStyle(isFavorite ? .yellow : .secondary)
                            .font(.title3)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                TextField("Note", text: $note, axis: .vertical)
            }

            SpotPhotoPicker(photoData: $photoData, isLoading: $isLoadingPhoto)
            CoordinateFields(latitude: $latitude, longitude: $longitude)

            if let coordinate {
                Section("Map") {
                    PlaceMapView(name: name, latitude: coordinate.latitude, longitude: coordinate.longitude)
                        .frame(height: 180)
                        .allowsHitTesting(false)
                }
            }

            Section {
                Button("Save Place", action: save)
                    .disabled(!canSave || mapsImport.isImporting || isLoadingPhoto)
            } footer: {
                if let guide {
                    Text("The place will be added to \(guide.name).")
                } else {
                    Text("The place will be saved in Collection.")
                }
            }
        }
        .onDisappear { mapsImport.cancelImport() }
        .navigationTitle("New Place")
        .operationError("Couldn't Save Place", message: $saveError)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.headline)
                }
                .accessibilityLabel("Close")
            }
        }
    }

    private func save() {
        guard let coordinate, canSave else { return }
        let draft = PlaceDraft(name: name, address: address, coordinate: coordinate,
                               note: note, isFavorite: isFavorite, photoData: photoData)
        do {
            try SavedPlaceService().create(draft, addingTo: guide, in: modelContext)
            dismiss()
        } catch {
            saveError = "Your place couldn't be saved. Your entries are still here. Please try again.\n\(error.localizedDescription)"
        }
    }

    private func applyImportedPlace(_ place: AppleMapsPlace) {
        latitude = SpotCoordinate.text(for: place.coordinate.latitude)
        longitude = SpotCoordinate.text(for: place.coordinate.longitude)
        if address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || address == suggestedAddress {
            let importedAddress = place.address ?? place.name
            address = importedAddress ?? ""
            suggestedAddress = importedAddress
        }
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let importedName = place.name {
            name = importedName
        }
    }
}
