import SwiftUI
import SwiftData

struct CollectionView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Guide.name) private var guides: [Guide]
    @Query(sort: \SavedPlace.name) private var places: [SavedPlace]

    private enum Segment { case guides, saved, visited }

    @State private var segment: Segment = .guides
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showNewGuide = false
    @State private var showNewPlace = false
    @State private var deleteError: String?

    private var favorites: [SavedPlace] { places.filter(\.isFavorite) }
    private var visited: [SavedPlace] { places.filter(\.isVisited) }
    private var custom: [SavedPlace] { places.filter(\.isCustom) }

    // Only two rows are shown. Avoid sorting the entire library on every update.
    private var recentPlaces: [SavedPlace] {
        guard let newest = places.max(by: { $0.createdAt < $1.createdAt }) else { return [] }
        let previous = places.lazy.filter { $0.id != newest.id }.max { $0.createdAt < $1.createdAt }
        return [newest, previous].compactMap { $0 }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Collection", selection: $segment) {
                    Text("Guides").tag(Segment.guides)
                    Text("Saved").tag(Segment.saved)
                    Text("Visited").tag(Segment.visited)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)

                List {
                    switch segment {
                    case .guides:
                        guidesSection
                        if !places.isEmpty {
                            Section {
                                ForEach(recentPlaces) { place in
                                    placeLink(place)
                                }
                            } header: {
                                HStack {
                                    Text("Recently saved")
                                    Spacer()
                                    if places.count > 2 {
                                        Button("See All") { segment = .saved }
                                            .accessibilityLabel("See all saved places")
                                    }
                                }
                            }
                        }
                    case .saved:
                        favoritesSection
                        allPlacesSection
                        customSection
                    case .visited:
                        visitedSection
                    }
                }
                .listStyle(.insetGrouped)
                .contentMargins(.top, 8, for: .scrollContent)
                .id(segment)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Collection")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("New Guide", systemImage: "plus") { showNewGuide = true }
                        Button("New Place", systemImage: "mappin.and.ellipse") { showNewPlace = true }
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showNewGuide) { CreateGuideView() }
            .sheet(isPresented: $showNewPlace) {
                NavigationStack { AddPlaceView() }
            }
            .operationError("Couldn't Delete Guide", message: $deleteError)
        }
    }

    private var favoritesSection: some View {
        Section("Favorites") {
            if favorites.isEmpty {
                Text("Save a place from Atlas or mark a place as a favorite.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(favorites) { place in
                    placeLink(place)
                }
            }
        }
    }

    private var visitedSection: some View {
        Section("Visited") {
            if visited.isEmpty {
                Text("Places you mark as visited appear here.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(visited) { place in
                    placeLink(place)
                }
            }
        }
    }

    private var guidesSection: some View {
        Section {
            if guides.isEmpty {
                Text("Create a guide to collect places.")
                    .foregroundStyle(.secondary)
                Button("New Guide", systemImage: "plus") { showNewGuide = true }
            } else {
                ForEach(guides) { guide in
                    NavigationLink { GuideDetailView(guide: guide) } label: {
                        guideRow(guide)
                    }
                    .confirmDeleteSwipeAction(
                        title: "Delete Guide?",
                        message: "Only the guide is deleted. Its places, photos and visit logs stay in Collection."
                    ) {
                        delete(guide)
                    }
                }
            }
        }
    }

    private var allPlacesSection: some View {
        Section("All Places") {
            if places.isEmpty {
                Text("Places you save or add appear here.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(places) { place in
                    placeLink(place)
                }
            }
        }
    }

    private var customSection: some View {
        Section("Custom Places") {
            if custom.isEmpty {
                Text("Places you add yourself appear here.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(custom) { place in
                    placeLink(place)
                }
            }
        }
    }

    private func guideRow(_ guide: Guide) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "map")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 44, height: 44)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                Text(guide.name).font(.body.weight(.medium))
                Text(guide.entries.count == 1 ? "1 place" : "\(guide.entries.count) places")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let note = guide.note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func placeLink(_ place: SavedPlace) -> some View {
        NavigationLink { PlaceDetailView(place: place) } label: {
            placeRow(place)
                .padding(.vertical, 4)
        }
    }

    private func placeRow(_ place: SavedPlace) -> some View {
        HStack(spacing: 12) {
            Image(systemName: place.isVisited ? "checkmark.circle.fill" : "mappin.circle")
                .foregroundStyle(place.isVisited ? .green : .secondary)
                .frame(width: 24)
                .accessibilityLabel(place.isVisited ? "Visited" : "Not visited")
            VStack(alignment: .leading, spacing: 4) {
                Text(place.name).font(.body.weight(.medium))
                if let work = place.sourceAnimeTitle, !work.isEmpty {
                    Text(work)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    if place.isFavorite {
                        Label("Favorite", systemImage: "star.fill")
                            .foregroundStyle(.secondary)
                    }
                    if place.isCustom {
                        Text("Custom")
                    }
                    if !place.guideEntries.isEmpty {
                        Text(place.guideEntries.count == 1
                             ? "1 guide"
                             : "\(place.guideEntries.count) guides")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func delete(_ guide: Guide) {
        do {
            try GuideService().delete(guide, in: modelContext)
        } catch {
            deleteError = "The guide couldn't be deleted. Please try again.\n\(error.localizedDescription)"
        }
    }
}
