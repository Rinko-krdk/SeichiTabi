//
//  EditSpotView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/13.
//

import SwiftUI
import SwiftData

struct EditSpotView: View {
    private enum Field: CaseIterable { case name, address, coordinate, favorite, visited, photo }
    
    let spot: PilgrimageSpot
    
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var autosave = EditorAutosave<Field>()
    @State private var confirmsDiscard = false
    @State private var stagedPhotoDuringConfirmation = false
    
    @State private var name: String
    @State private var address: String
    @State private var photoData: Data?
    @State private var isLoadingPhoto = false
    @State private var isFavorite: Bool
    @State private var isVisited: Bool
    @State private var latitude: String
    @State private var longitude: String
    
    @State private var showMap = false
    
    init(spot: PilgrimageSpot) {
        self.spot = spot
        _name = State(initialValue: spot.name)
        _address = State(initialValue: spot.address)
        _photoData = State(initialValue: spot.photoData)
        _isFavorite = State(initialValue: spot.isFavorite)
        _isVisited = State(initialValue: spot.isVisited)
        _latitude = State(initialValue: SpotCoordinate.text(for: spot.latitude))
        _longitude = State(initialValue: SpotCoordinate.text(for: spot.longitude))
    }
    
    private var hasValidName: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    
    private var coordinate: SpotCoordinate? {
        SpotCoordinate.from(latitude: latitude, longitude: longitude)
    }

    var body: some View {
        Form {
            Section("Spot") {
                TextField("Name", text: tracking($name) { value in
                    stage(.name, timing: .afterTyping, change: hasValidName ? .name(value) : nil)
                })
                if !hasValidName {
                    Text("Spot name is required.").font(.caption).foregroundStyle(.red)
                }
                TextField("Address", text: tracking($address) {
                    stage(.address, timing: .afterTyping, change: .address($0))
                })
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
                Toggle("Visited", isOn: tracking($isVisited) {
                    stage(.visited, timing: .immediate, change: .visited($0))
                })
            }
            if let title = spot.sourceAnimeTitle, !title.isEmpty {
                Section("Source Work") { Text(title) }
            }
            if !isVisited {
                SpotPhotoPicker(photoData: tracking($photoData, didChange: stagePhoto), isLoading: $isLoadingPhoto)
            }
            CoordinateFields(
                latitude: tracking($latitude) { _ in stageCoordinates() },
                longitude: tracking($longitude) { _ in stageCoordinates() },
                onEditingEnded: finishCoordinateEdit
            )
            VisitLogsSection(spot: spot)

            Section("Map") {
                ZStack {
                    SpotMapView(name: name, latitude: coordinate?.latitude ?? .nan, longitude: coordinate?.longitude ?? .nan)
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
                .buttonStyle(.plain)
                .fullScreenCover(isPresented: $showMap) {
                    NavigationStack {
                        SpotMapDetailView(name: name, latitude: coordinate?.latitude ?? .nan, longitude: coordinate?.longitude ?? .nan)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            EditorSaveFeedback(message: autosave.errorMessage, retry: autosave.retryFailures)
        }
        .navigationTitle("Edit Spot")
        .navigationBarBackButtonHidden()
        .toolbarVisibility(.hidden, for: .tabBar)
        .toolbar {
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

    private func stage(_ field: Field, timing: EditorAutosave<Field>.Timing, change: SpotEdit?) {
        let save: (() throws -> Void)? = change.map { change in
            { [spot, context = modelContext] in
                try SpotSaveService().update(spot, change: change, in: context)
            }
        }
        autosave.stage(field, timing: timing, save: save)
    }

    private func stageCoordinates() {
        stage(.coordinate, timing: .deferred, change: coordinate.map(SpotEdit.coordinate))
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
}

#Preview("Visit logs") {
    let sample = PreviewSampleData.makeVisitLogSample(hasLogs: true)
    NavigationStack {
        EditSpotView(spot: sample.spot)
    }
    .modelContainer(sample.container)
}

#Preview("Visited without logs") {
    let sample = PreviewSampleData.makeVisitLogSample(hasLogs: false)
    NavigationStack {
        EditSpotView(spot: sample.spot)
    }
    .modelContainer(sample.container)
}
