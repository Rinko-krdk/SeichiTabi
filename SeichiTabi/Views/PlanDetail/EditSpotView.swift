//
//  EditSpotView.swift
//  SeichiTabi
//
//  Created by Rinko  on 2026/7/13.
//

import SwiftUI

struct EditSpotView: View {
    
    let spot: PilgrimageSpot
    
    @Environment(\.dismiss) private var dismiss
    
    @State private var name: String
    @State private var address: String
    @State private var isFavorite: Bool
    @State private var isVisited: Bool
    
    init(spot: PilgrimageSpot) {
        self.spot = spot
        _name = State(initialValue: spot.name)
        _address = State(initialValue: spot.address)
        _isFavorite = State(initialValue: spot.isFavorite)
        _isVisited = State(initialValue: spot.isVisited)
    }
    
    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    
    var body: some View {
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
                Toggle("Visited", isOn: $isVisited)
            }
            Section {
                Button("Save") {
                    spot.name = name
                    spot.address = address
                    spot.isFavorite = isFavorite
                    spot.isVisited = isVisited
                    dismiss()
                }
                .disabled(!canSave)
            }
        }
        .navigationTitle("Edit Spot")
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
