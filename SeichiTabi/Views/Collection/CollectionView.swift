import SwiftUI
import SwiftData

struct CollectionView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Guide.name) private var guides: [Guide]
    @Query(sort: \SavedPlace.name) private var places: [SavedPlace]

    @State private var showNewGuide = false
    @State private var showNewPlace = false
    @State private var deleteError: String?

    private var favorites: [SavedPlace] { places.filter(\.isFavorite) }
    private var visited: [SavedPlace] { places.filter(\.isVisited) }
    private var custom: [SavedPlace] { places.filter(\.isCustom) }

    var body: some View {
        NavigationStack {
            List {
                favoritesSection
                visitedSection
                guidesSection
                allPlacesSection
                customSection
            }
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
                    NavigationLink { PlaceDetailView(place: place) } label: {
                        placeRow(place)
                    }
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
                    NavigationLink { PlaceDetailView(place: place) } label: {
                        placeRow(place)
                    }
                }
            }
        }
    }

    private var guidesSection: some View {
        Section("My Guides") {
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
                    NavigationLink { PlaceDetailView(place: place) } label: {
                        placeRow(place)
                    }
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
                    NavigationLink { PlaceDetailView(place: place) } label: {
                        placeRow(place)
                    }
                }
            }
        }
    }

    private func guideRow(_ guide: Guide) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "map")
                .font(.title3)
                .foregroundStyle(.blue)
                .frame(width: 44, height: 44)
                .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                Text(guide.name)
                Text("\(guide.entries.count) places")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let note = guide.note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private func placeRow(_ place: SavedPlace) -> some View {
        HStack(spacing: 12) {
            Image(systemName: place.isVisited ? "checkmark.circle.fill" : "mappin.circle")
                .foregroundStyle(place.isVisited ? .green : .secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(place.name)
                if let work = place.sourceAnimeTitle, !work.isEmpty {
                    Text(work)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    if place.isFavorite {
                        Label("Favorite", systemImage: "star.fill")
                            .foregroundStyle(.yellow)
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
