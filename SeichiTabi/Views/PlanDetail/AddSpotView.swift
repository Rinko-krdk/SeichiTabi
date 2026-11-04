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
    
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var saveError: String?
    @State private var name = ""
    @State private var address = ""
    @State private var latitude = ""
    @State private var longitude = ""
    @State private var isFavorite = false
    
    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && coordinate != nil
    }
    
    private var coordinate: SpotCoordinate? {
        SpotCoordinate.from(latitude: latitude, longitude: longitude)
    }

    private func save() {
        guard let coordinate, canSave else { return }
        let draft = SpotDraft(name: name, address: address, coordinate: coordinate,
                              isFavorite: isFavorite, isVisited: false)
        do {
            try SpotSaveService().add(draft, to: plan, in: modelContext)
            dismiss()
        } catch {
            saveError = "Your spot couldn't be saved. Your entries are still here. Please try again.\n\(error.localizedDescription)"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Spot") {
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
                }
                CoordinateFields(latitude: $latitude, longitude: $longitude)
                Section {
                    Button("Save", action: save)
                        .disabled(!canSave)
                }
            }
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
                }
            }
        }
    }
}
