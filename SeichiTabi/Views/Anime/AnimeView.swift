import SwiftData
import SwiftUI

struct AnimeView: View {
    let model: AtlasViewModel
    @Query(sort: \SavedPlace.name) private var savedPlaces: [SavedPlace]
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
                    if model.filter.workID != nil { filters }
                    let results = AtlasFilter().search(index.works, query: query)
                    Section("Works") {
                        if results.isEmpty {
                            if query.isEmpty {
                                Label("No works available", systemImage: "books.vertical")
                                    .foregroundStyle(.secondary)
                            } else {
                                ContentUnavailableView.search(text: query)
                            }
                        }
                        ForEach(results) { work in
                            NavigationLink {
                                workDetail(work)
                            } label: {
                                HStack(spacing: 12) {
                                    WorkCoverIcon(workID: work.id, media: model.media, covers: model.covers)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(work.title).font(.body.weight(.medium))
                                        if let title = work.localizedTitle, title != work.title {
                                            Text(title).font(.subheadline).foregroundStyle(.secondary)
                                        }
                                        Text(work.points.count == 1 ? "1 location" : "\(work.points.count) locations")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                } else if model.isLoading {
                    ProgressView("Loading catalogue")
                } else if !model.isRefreshing && model.refreshError == nil {
                    ContentUnavailableView {
                        Label("Catalogue unavailable", systemImage: "books.vertical")
                    } description: {
                        Text(model.indexError ?? "No catalogue is available on this device.")
                    }
                }
            }
            .searchable(text: $query, prompt: "Search works")
            .navigationTitle("Anime")
            .task { await model.loadIndex() }
        }
    }

    private var filters: some View {
        Section("Map Filters") {
            if let workID = model.filter.workID, let work = model.index?.worksByID[workID] {
                LabeledContent("Work", value: work.title)
                Button("Clear Work Filter") { model.filter.workID = nil }
            }
        }
    }

    private var favoriteLocations: some View {
        let saved = savedPlaces.filter { place in
            place.isFavorite
                && (query.isEmpty
                    || place.name.localizedStandardContains(query)
                    || (place.sourceAnimeTitle?.localizedStandardContains(query) ?? false))
        }
        return Section("Favorites") {
            if saved.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView("No favorite places", systemImage: "heart",
                                           description: Text("Mark a location as a favorite in Atlas."))
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
            ForEach(saved) { place in
                NavigationLink {
                    PlaceDetailView(place: place)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(place.name)
                        if let work = place.sourceAnimeTitle, !work.isEmpty {
                            Text(work).font(.subheadline).foregroundStyle(.secondary)
                        }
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
                        AtlasSpotDetailView(point: point, model: model)
                    } label: {
                        AnimeSpotRow(point: point, model: model,
                                            savedName: savedPlaces.first { $0.atlasKey == point.id }?.name)
                    }
                }
            }
        }
        .navigationTitle(work.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AnimeSpotRow: View {
    let point: AtlasPoint
    let model: AtlasViewModel
    let savedName: String?
    @Environment(\.displayScale) private var displayScale
    @State private var detail: AtlasSpotDetail?
    @State private var publicTitle: String?
    @State private var preview: CGImage?

    private var name: String {
        [savedName, detail?.name, detail?.localizedName, publicTitle]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty && $0 != point.id.pointID && $0 != String(point.id.bangumiID)
                && $0 != String(localized: "Pilgrimage Location") }
            ?? String(localized: "Unnamed Spot")
    }

    var body: some View {
        HStack(spacing: 12) {
            Color(uiColor: .secondarySystemFill)
                .frame(width: 84, height: 63)
                .overlay {
                    if let preview {
                        Image(decorative: preview, scale: displayScale)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "photo").foregroundStyle(.secondary)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.body.weight(.medium))
                Text(point.coordinate.atlasLabel).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .task(id: model.detailRevision) {
            let record = try? await model.store.detail(for: point.id)
            guard !Task.isCancelled else { return }
            detail = record
            publicTitle = nil
            let image = await model.spotThumbnail(for: point.id, record: record) { publicTitle = $0 }
            if !Task.isCancelled { preview = image }
        }
    }
}

extension SpotCoordinate {
    var atlasLabel: String {
        "\(latitude.formatted(.number.precision(.fractionLength(0...6)))), \(longitude.formatted(.number.precision(.fractionLength(0...6))))"
    }
}
