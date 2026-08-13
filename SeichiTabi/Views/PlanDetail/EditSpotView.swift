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
    @State private var latitude: Double
    @State private var longitude: Double
    
    @State private var showMap = false
    
    init(spot: PilgrimageSpot) {
        self.spot = spot
        _name = State(initialValue: spot.name)
        _address = State(initialValue: spot.address)
        _isFavorite = State(initialValue: spot.isFavorite)
        _isVisited = State(initialValue: spot.isVisited)
        _latitude = State(initialValue: spot.latitude)
        _longitude = State(initialValue: spot.longitude)
    }
    
    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    
    var body: some View {
        Form {
            Section("Spot") {
                TextField("Name", text: $name)
                TextField("Address", text: $address)
                TextField("Latitude", value: $latitude, format: .number)
                TextField("Longitude", value: $longitude, format: .number)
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
                    spot.latitude = latitude
                    spot.longitude = longitude
                    dismiss()
                }
                .disabled(!canSave)
            }
            Section("Map") {
                ZStack {
                    SpotMapView(name: name, latitude: latitude, longitude: longitude)
                        .allowsHitTesting(false)

                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            showMap = true
                        }
                }
                .frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .buttonStyle(.plain)
                .fullScreenCover(isPresented: $showMap) {
                    NavigationStack {
                        SpotMapDetailView(name: name, latitude: latitude, longitude: longitude)
                    }
                }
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
