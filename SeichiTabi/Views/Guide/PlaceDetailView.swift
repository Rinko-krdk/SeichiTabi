import MapKit
import SwiftUI
import SwiftData

struct PlaceDetailView: View {
    private enum Field: CaseIterable { case name, favorite, photo, coordinate }

    let place: SavedPlace

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var autosave = EditorAutosave<Field>()
    @State private var confirmsDiscard = false
    @State private var stagedPhotoDuringConfirmation = false

    @State private var name: String
    @State private var photoData: Data?
    @State private var isLoadingPhoto = false
    @State private var isFavorite: Bool
    @State private var latitude: String
    @State private var longitude: String
    @State private var showMap = false
    @State private var confirmDelete = false
    @State private var deleteError: String?
    @State private var showAddToGuide = false
    @State private var navigationError: String?
    @State private var showCompare = false

    init(place: SavedPlace) {
        self.place = place
        _name = State(initialValue: place.name)
        _photoData = State(initialValue: place.photoData)
        _isFavorite = State(initialValue: place.isFavorite)
        _latitude = State(initialValue: SpotCoordinate.text(for: place.latitude))
        _longitude = State(initialValue: SpotCoordinate.text(for: place.longitude))
    }

    private var hasValidName: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var coordinate: SpotCoordinate? {
        SpotCoordinate.from(latitude: latitude, longitude: longitude)
    }

    var body: some View {
        Form {
            Section("Place") {
                TextField("Name", text: tracking($name) { value in
                    stage(.name, timing: .afterTyping, change: hasValidName ? .name(value) : nil)
                })
                if !hasValidName {
                    Text("Place name is required.").font(.caption).foregroundStyle(.red)
                }
                Button {
                    isFavorite.toggle()
                    stage(.favorite, timing: .immediate, change: .favorite(isFavorite))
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
            }
            if let work = place.sourceAnimeTitle, !work.isEmpty {
                Section("Source Work") { Text(work) }
            }
            SpotPhotoPicker(photoData: tracking($photoData, didChange: stagePhoto), isLoading: $isLoadingPhoto)
            Section {
                ComparePhotosEntry(style: .formRow) { showCompare = true }
            }
            CoordinateFields(
                latitude: tracking($latitude) { _ in stageCoordinates() },
                longitude: tracking($longitude) { _ in stageCoordinates() },
                onEditingEnded: finishCoordinateEdit
            )
            VisitLogsSection(place: place)

            Section("Map") {
                ZStack {
                    PlaceMapView(name: name,
                                 latitude: coordinate?.latitude ?? .nan,
                                 longitude: coordinate?.longitude ?? .nan,
                                 workID: place.anitabiBangumiID)
                        .allowsHitTesting(false)
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if coordinate != nil {
                                finishCoordinateEdit()
                                showMap = true
                            }
                        }
                }
                .frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .fullScreenCover(isPresented: $showMap) {
                    NavigationStack {
                        PlaceMapDetailView(name: name,
                                           latitude: coordinate?.latitude ?? .nan,
                                           longitude: coordinate?.longitude ?? .nan,
                                           workID: place.anitabiBangumiID)
                    }
                }
            }

            Section {
                Button("Delete Place", systemImage: "trash", role: .destructive) {
                    confirmDelete = true
                }
            } footer: {
                Text(place.guideEntries.isEmpty
                     ? "This place is not in any guide."
                     : place.guideEntries.count == 1
                        ? "This place is in 1 guide."
                        : "This place is in \(place.guideEntries.count) guides.")
            }
        }
        .safeAreaInset(edge: .bottom) {
            EditorSaveFeedback(message: autosave.errorMessage, retry: autosave.retryFailures)
        }
        .navigationTitle("Place")
        .navigationBarBackButtonHidden()
        .toolbarVisibility(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Add to Guide", systemImage: "text.badge.plus") { showAddToGuide = true }
                    Button("Navigate", systemImage: "arrow.triangle.turn.up.right.diamond.fill") { navigate() }
                } label: {
                    Label("Place Actions", systemImage: "ellipsis.circle")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Close", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
            }
        }
        .alert("Leave with unsaved changes?", isPresented: $confirmsDiscard) {
            Button("Keep Editing", role: .cancel, action: keepEditing)
            Button("Discard Unsaved Changes", role: .destructive, action: finish)
        } message: {
            if isLoadingPhoto {
                Text("A photo is still loading. Your saved changes will be kept.")
            } else {
                Text("Your saved changes will be kept.")
            }
        }
        .confirmationDialog("Delete this place?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Place", role: .destructive, action: deletePlace)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its photo and visit logs will be deleted. It will be removed from every guide.")
        }
        .operationError("Couldn't Delete Place", message: $deleteError)
        .operationError("Couldn't Navigate", message: $navigationError)
        .sheet(isPresented: $showAddToGuide) {
            AddPlaceToGuideView(place: place)
        }
        .fullScreenCover(isPresented: $showCompare) {
            ComparePhotosView(input: ComparePhotosInput(
                referencePoint: place.atlasKey,
                atlas: nil,
                savedPhotoData: place.photoData, placeName: place.name, workName: place.sourceAnimeTitle
            ))
        }
    }

    private func tracking<Value: Equatable>(
        _ binding: Binding<Value>, didChange: @escaping (Value) -> Void
    ) -> Binding<Value> {
        Binding(get: { binding.wrappedValue }, set: { value in
            guard value != binding.wrappedValue else { return }
            binding.wrappedValue = value
            didChange(value)
        })
    }

    private func stage(_ field: Field, timing: EditorAutosave<Field>.Timing, change: PlaceEdit?) {
        let save: (() throws -> Void)? = change.map { change in
            { [place, context = modelContext] in
                try SavedPlaceService().update(place, change: change, in: context)
            }
        }
        autosave.stage(field, timing: timing, save: save)
    }

    private func stageCoordinates() {
        stage(.coordinate, timing: .deferred, change: coordinate.map(PlaceEdit.coordinate))
    }

    private func finishCoordinateEdit() {
        if !confirmsDiscard { autosave.commit(.coordinate) }
    }

    private func stagePhoto(_ data: Data?) {
        let shouldDefer = confirmsDiscard
        if shouldDefer { stagedPhotoDuringConfirmation = true }
        stage(.photo, timing: shouldDefer ? .deferred : .immediate, change: .photo(data))
    }

    private func keepEditing() {
        if stagedPhotoDuringConfirmation {
            stagedPhotoDuringConfirmation = false
            autosave.commit(.photo)
        }
    }

    private func close() {
        autosave.flush()
        if autosave.hasUnsavedChanges || isLoadingPhoto { confirmsDiscard = true }
        else { finish() }
    }

    private func finish() {
        autosave.finish()
        dismiss()
    }

    private func navigate() {
        guard let coordinate, coordinate.isValid else {
            navigationError = "This place does not have valid coordinates."
            return
        }
        let item = MKMapItem(
            location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude),
            address: nil
        )
        item.name = name
        if !item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking]) {
            navigationError = "Apple Maps could not be opened."
        }
    }

    private func deletePlace() {
        do {
            try SavedPlaceService().delete(place, in: modelContext)
            dismiss()
        } catch {
            deleteError = "The place couldn't be deleted. Please try again.\n\(error.localizedDescription)"
        }
    }
}
