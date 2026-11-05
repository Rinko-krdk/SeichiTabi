//
//  EditSpotView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/13.
//

import SwiftUI
import SwiftData

struct EditSpotView: View {
    
    let spot: PilgrimageSpot
    
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var saveError: String?
    
    @State private var name: String
    @State private var address: String
    @State private var note: String
    @State private var photoData: Data?
    @State private var isLoadingPhoto = false
    @State private var referencePhotoData: Data?
    @State private var isLoadingReference = false
    @State private var isFavorite: Bool
    @State private var isVisited: Bool
    @State private var latitude: String
    @State private var longitude: String
    
    @State private var showMap = false
    @State private var showVisitEditor = false
    
    init(spot: PilgrimageSpot) {
        self.spot = spot
        _name = State(initialValue: spot.name)
        _address = State(initialValue: spot.address)
        _note = State(initialValue: spot.note ?? "")
        _photoData = State(initialValue: spot.photoData)
        _referencePhotoData = State(initialValue: spot.referencePhotoData)
        _isFavorite = State(initialValue: spot.isFavorite)
        _isVisited = State(initialValue: spot.isVisited)
        _latitude = State(initialValue: SpotCoordinate.text(for: spot.latitude))
        _longitude = State(initialValue: SpotCoordinate.text(for: spot.longitude))
    }
    
    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && coordinate != nil
    }
    
    private var coordinate: SpotCoordinate? {
        SpotCoordinate.from(latitude: latitude, longitude: longitude)
    }

    private func save() {
        guard let coordinate, canSave else { return }
        let draft = SpotDraft(name: name, address: address, coordinate: coordinate,
                              isFavorite: isFavorite, isVisited: isVisited, note: note.isEmpty ? nil : note, photoData: photoData, referencePhotoData: referencePhotoData)
        do {
            try SpotSaveService().update(spot, with: draft, in: modelContext)
            dismiss()
        } catch {
            saveError = "Your spot couldn't be saved. Your entries are still here. Please try again.\n\(error.localizedDescription)"
        }
    }

    var body: some View {
        Form {
            Section("Spot") {
                TextField("Name", text: $name)
                TextField("Address", text: $address)
                TextField("Note", text: $note, axis: .vertical)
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
                Toggle("Visited", isOn: $isVisited)
            }
            if let title = spot.sourceAnimeTitle, !title.isEmpty {
                Section("Source Work") { Text(title) }
            }
            if !isVisited {
                SpotPhotoPicker(photoData: $photoData, isLoading: $isLoadingPhoto)
                SpotPhotoPicker(photoData: $referencePhotoData, isLoading: $isLoadingReference, title: "Camera Reference")
            }
            CoordinateFields(latitude: $latitude, longitude: $longitude)
            Section {
                Button("Save", action: save)
                    .disabled(!canSave || isLoadingPhoto || isLoadingReference)
            }
            Section {
                Button("Add Visit Log", systemImage: "camera.badge.ellipsis") { showVisitEditor = true }
                if !isVisited {
                    Text("New records use the saved camera reference. Save reference edits before adding a record.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            VisitLogsSection(spot: spot)

            Section("Map") {
                ZStack {
                    SpotMapView(name: name, latitude: coordinate?.latitude ?? .nan, longitude: coordinate?.longitude ?? .nan)
                        .allowsHitTesting(false)

                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if coordinate != nil { showMap = true }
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
        .sheet(isPresented: $showVisitEditor, onDismiss: { isVisited = spot.isVisited }) {
            VisitLogEditorView(spot: spot)
        }
        .navigationTitle("Edit Spot")
        .operationError("Couldn't Save Spot", message: $saveError)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                }
            }
        }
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
