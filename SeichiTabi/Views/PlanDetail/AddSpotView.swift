//
//  AddSpotView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/21.
//

import SwiftUI
import SwiftData

struct AddSpotView: View {
    let plan: PilgrimagePlan
    let candidate: AnitabiSpotCandidate?
    private let onSaved: (() -> Void)?
    
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var saveError: String?
    @State private var name = ""
    @State private var address = ""
    @State private var latitude = ""
    @State private var longitude = ""
    @State private var isFavorite = false
    @State private var note = ""
    @State private var photoData: Data?
    @State private var isLoadingPhoto = false
    @State private var referencePhotoData: Data?
    @State private var isLoadingReference = false
    @Environment(\.openURL) private var openURL
    @State private var mapsLink = ""
    @State private var isImporting = false
    @State private var importError: String?
    @State private var importID = UUID()
    @State private var suggestedAddress: String?

    init(plan: PilgrimagePlan, candidate: AnitabiSpotCandidate? = nil, onSaved: (() -> Void)? = nil) {
        self.plan = plan
        self.candidate = candidate
        self.onSaved = onSaved
        _name = State(initialValue: candidate?.name ?? "")
        if let coordinate = candidate?.coordinate {
            _latitude = State(initialValue: SpotCoordinate.text(for: coordinate.latitude))
            _longitude = State(initialValue: SpotCoordinate.text(for: coordinate.longitude))
        }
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
                              isFavorite: isFavorite, isVisited: false, note: note.isEmpty ? nil : note,
                              photoData: photoData, referencePhotoData: referencePhotoData, anitabiSource: candidate?.source)
        do {
            try SpotSaveService().add(draft, to: plan, in: modelContext)
            if let onSaved { onSaved() } else { dismiss() }
        } catch let error as SpotSaveError {
            saveError = error.localizedDescription
        } catch {
            saveError = "Your spot couldn't be saved. Your entries are still here. Please try again.\n\(error.localizedDescription)"
        }
    }

    var body: some View {
        Form {
            if let candidate {
                Section("From Anitabi") {
                    Text(candidate.source.workTitle)
                    if coordinate == nil {
                        Text("Needs coordinates").foregroundStyle(.secondary)
                    }
                    if let url = candidate.mapURL {
                        Link(destination: url) { Label("View in Anitabi", systemImage: "arrow.up.right.square") }
                    }
                    if let imageURL = candidate.source.imageURL,
                       let origin = candidate.source.origin, let originURL = candidate.source.originURL {
                        AsyncImage(url: imageURL) { phase in
                            if let image = phase.image {
                                image.resizable().scaledToFit().frame(maxHeight: 180)
                                    .accessibilityLabel("Anime screenshot")
                            }
                        }
                        Link("Source: \(origin)", destination: originURL).font(.caption)
                    }
                }
            }
            Section {
                Button("Open Apple Maps", systemImage: "arrow.up.right.square") {
                    openURL(URL(string: "maps://")!) { accepted in
                        if !accepted { importError = "Apple Maps isn't available on this device." }
                    }
                }
                TextField("Paste Apple Maps location link", text: $mapsLink, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Import Location") { Task { await importLocation() } }
                    .disabled(isImporting || mapsLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if isImporting { ProgressView("Reading location…") }
                if let importError { Text(importError).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("From Apple Maps") } footer: {
                Text("In Apple Maps, select a place or drop a pin, choose Share and Copy Link, then paste it here. Review the fields before saving.")
            }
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
            }
            SpotPhotoPicker(photoData: $photoData, isLoading: $isLoadingPhoto)
            SpotPhotoPicker(photoData: $referencePhotoData, isLoading: $isLoadingReference, title: "Camera Reference")
            CoordinateFields(latitude: $latitude, longitude: $longitude)
            if candidate != nil, let coordinate {
                Section("Map") {
                    SpotMapView(name: name, latitude: coordinate.latitude, longitude: coordinate.longitude)
                        .frame(height: 180)
                        .allowsHitTesting(false)
                }
            }
            Section {
                Button("Save", action: save)
                    .disabled(!canSave || isImporting || isLoadingPhoto || isLoadingReference)
            }
        }
        .onChange(of: mapsLink) { importID = UUID(); isImporting = false; importError = nil }
        .onDisappear { importID = UUID() }
        .navigationTitle("New Spot")
        .operationError("Couldn't Save Spot", message: $saveError)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                }
                .accessibilityLabel("Close")
            }
        }
    }
    private func importLocation() async {
        guard !isImporting else { return }
        let token = UUID(); importID = token
        isImporting = true; importError = nil
        defer { if importID == token { isImporting = false } }
        do {
            let place = try await AppleMapsLinkService().resolve(mapsLink)
            guard importID == token, !Task.isCancelled else { return }
            latitude = SpotCoordinate.text(for: place.coordinate.latitude)
            longitude = SpotCoordinate.text(for: place.coordinate.longitude)
            if address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || address == suggestedAddress {
                let importedAddress = place.address ?? place.name
                address = importedAddress ?? ""
                suggestedAddress = importedAddress
            }
        } catch {
            guard importID == token else { return }
            importError = error.localizedDescription
        }
    }

}
