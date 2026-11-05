import SwiftUI
import MapKit

struct SpotMapPickerView: View {
    let initialCoordinate: SpotCoordinate?
    let onSelect: (MapSpotSelection) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var position: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 35.68, longitude: 139.76),
        span: MKCoordinateSpan(latitudeDelta: 0.3, longitudeDelta: 0.3)))
    @State private var visibleRegion: MKCoordinateRegion?
    @State private var model = SpotMapPickerViewModel()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    TextField("Place or address", text: $model.query)
                        .submitLabel(.search)
                        .onSubmit { Task { await model.search(region: visibleRegion) } }
                    Button("Search") { Task { await model.search(region: visibleRegion) } }
                        .disabled(model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isSearching)
                }
                .padding()
                if model.isSearching { ProgressView("Searching…").padding(.bottom, 8) }
                if let searchError = model.searchError {
                    VStack {
                        Text(searchError).font(.footnote).foregroundStyle(.secondary)
                        Button("Retry Search") { Task { await model.search(region: visibleRegion) } }
                    }.padding(.horizontal)
                } else if model.searched && model.results.isEmpty && !model.isSearching {
                    Text("No places found. Try another search or tap the map.")
                        .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                }
                if !model.results.isEmpty {
                    List {
                        ForEach(model.results) { item in
                            Button {
                                model.selectPlace(item)
                                position = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: item.coordinate.latitude, longitude: item.coordinate.longitude), span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)))
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(item.name ?? "Place")
                                    if let title = item.address { Text(title).font(.caption).foregroundStyle(.secondary) }
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .frame(maxHeight: 160)
                }
                MapReader { proxy in
                    Map(position: $position) {
                        if let selection = model.selection {
                            Marker(selection.name ?? "Selected location", coordinate: CLLocationCoordinate2D(
                                latitude: selection.coordinate.latitude, longitude: selection.coordinate.longitude))
                        }
                    }
                    .onMapCameraChange(frequency: .onEnd) { visibleRegion = $0.region }
                    .onTapGesture { point in
                        guard let coordinate = proxy.convert(point, from: .local) else { return }
                        let spotCoordinate = SpotCoordinate(latitude: coordinate.latitude, longitude: coordinate.longitude)
                        guard spotCoordinate.isValid else { return }
                        model.selectCoordinate(spotCoordinate)
                    }
                    .mapControls { MapCompass() }
                }
                .overlay(alignment: .top) {
                    Text("Tap the map to choose or adjust a location")
                        .font(.footnote).padding(8).background(.regularMaterial, in: Capsule()).padding(8)
                        .allowsHitTesting(false)
                }
            }
            .navigationTitle("Choose Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use Location") {
                        guard let selection = model.selection else { return }
                        onSelect(selection)
                        dismiss()
                    }.disabled(model.selection == nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let selection = model.selection {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(selection.name ?? "Selected location").font(.headline)
                        Text("\(selection.coordinate.latitude.formatted()), \(selection.coordinate.longitude.formatted())")
                            .font(.caption).foregroundStyle(.secondary)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                if model.isResolvingAddress { ProgressView("Looking up addresses…") }
                                ForEach(model.addressCandidates, id: \.self) { address in
                                    Button { model.chooseAddress(address) } label: {
                                        Label(address, systemImage: selection.address == address ? "checkmark.circle.fill" : "circle")
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .accessibilityAddTraits(selection.address == address ? .isSelected : [])
                                }
                                Button { model.chooseAddress(nil) } label: {
                                    Label("Don't fill an address", systemImage: selection.address == nil ? "checkmark.circle.fill" : "circle")
                                }
                                if !model.isResolvingAddress && model.addressCandidates.isEmpty {
                                    Text(model.addressError ?? "No address found. You can enter one later.").font(.footnote).foregroundStyle(.secondary)
                                    Button("Retry Address Lookup") { model.resolveAddress() }
                                }
                            }.padding(.vertical, 4)
                        }.frame(maxHeight: 180)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding().background(.regularMaterial)
                }
            }
            .onAppear {
                if let initialCoordinate, initialCoordinate.isValid {
                    model.selectCoordinate(initialCoordinate)
                    position = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: initialCoordinate.latitude, longitude: initialCoordinate.longitude), span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03)))
                }
            }
            .onDisappear { model.cancel() }
        }
    }

}
