//
//  AddSpotView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/21.
//

import SwiftUI

struct AddSpotView: View {
    let plan: PilgrimagePlan
    
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var latitude = 100.0
    @State private var longitude = 100.0
    @State private var isFavorite = false
    @State private var isVisited = false
    
    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Spot") {
                    TextField("Name", text: $name)
                    TextField("Address", text: $address)
                }
                Section {
                    Button("Save") {
                        let spot = PilgrimageSpot(name: name, address: address, latitude: latitude, longitude: longitude, isFavorite: isFavorite, isVisited: isVisited)
                        plan.spots.append(spot)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
            .navigationTitle("New Spot")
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
