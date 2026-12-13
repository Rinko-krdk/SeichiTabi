import SwiftUI

struct AtlasBrowseView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: AtlasViewModel
    let showOnMap: (AtlasPoint) -> Void
    let showWorkOnMap: (AtlasWork) -> Void

    @State private var query = ""
    @State private var favoritesOnly = false

    var body: some View {
        NavigationStack {
            List {
                if model.network != nil {
                    Section("Catalogue") {
                        Button("Refresh Catalogue", systemImage: "arrow.clockwise") {
                            Task { await model.refresh(force: true) }
                        }
                        .disabled(model.isLoading || model.isRefreshing)
                        if model.isRefreshing {
                            ProgressView(model.index == nil ? "Downloading map locations" : "Checking for updates")
                        }
                        if let error = model.refreshError {
                            Text(error).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Toggle("Favorites Only", isOn: $favoritesOnly)
                }
                if favoritesOnly {
                    favoriteLocations
                } else if let index = model.index {
                    filters
                    let results = AtlasFilter(seriesID: model.filter.seriesID).search(index.works, query: query)
                    Section("Works") {
                        if results.isEmpty {
                            Text("No matching works").foregroundStyle(.secondary)
                        }
                        ForEach(results) { work in
                            NavigationLink {
                                workDetail(work)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(work.title)
                                    if let title = work.localizedTitle, title != work.title {
                                        Text(title).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    Text("\(work.points.count) locations")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } else if model.isLoading {
                    ProgressView("Loading catalogue")
                }
            }
            .searchable(text: $query, prompt: "Work or series")
            .navigationTitle("Browse Atlas")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var filters: some View {
        Section("Map Filters") {
            Picker("Series", selection: Binding(
                get: { model.filter.seriesID },
                set: { series in model.filter = AtlasFilter(seriesID: series) }
            )) {
                Text("All Series").tag(nil as String?)
                ForEach(AtlasSeries.all) { series in
                    Text(series.title).tag(Optional(series.id))
                }
            }
            if let workID = model.filter.workID, let work = model.index?.worksByID[workID] {
                LabeledContent("Work", value: work.title)
                Button("Clear Work Filter") { model.filter.workID = nil }
            }
        }
    }

    private var favoriteLocations: some View {
        let saved = model.favorites.locations.filter { location in
            query.isEmpty || location.title.localizedStandardContains(query)
                || location.workTitle.localizedStandardContains(query)
        }
        return Section("Favorites") {
            if let error = model.favorites.readError {
                Text(error).foregroundStyle(.secondary)
            } else if saved.isEmpty {
                Text("No favorite locations").foregroundStyle(.secondary)
            }
            ForEach(saved) { location in
                NavigationLink {
                    AtlasSpotDetailView(point: location.point, model: model, showOnMap: showOnMap)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(location.title)
                        Text(location.workTitle).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func workDetail(_ work: AtlasWork) -> some View {
        List {
            Section {
                Button("Show Work on Map", systemImage: "map") { showWorkOnMap(work) }
                    .disabled(work.points.isEmpty)
            }
            Section("Locations") {
                if work.points.isEmpty {
                    Text("No mapped locations").foregroundStyle(.secondary)
                }
                ForEach(work.points) { point in
                    NavigationLink {
                        AtlasSpotDetailView(point: point, model: model, showOnMap: showOnMap)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(point.id.pointID)
                            Text(point.coordinate.atlasLabel).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle(work.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension SpotCoordinate {
    var atlasLabel: String {
        "\(latitude.formatted(.number.precision(.fractionLength(0...6)))), \(longitude.formatted(.number.precision(.fractionLength(0...6))))"
    }
}
