import SwiftUI
import SwiftData

struct GuideDetailView: View {
    let guide: Guide

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var showEditGuide = false
    @State private var showAddPlace = false
    @State private var showAddExisting = false
    @State private var showMap = false
    @State private var confirmDelete = false
    @State private var errorMessage: String?
    @State private var selectedPlace: SavedPlace?
    @State private var isShowingPlaceDetail = false

    private var entries: [GuidePlace] {
        guide.entries.sorted { $0.position < $1.position }
    }

    var body: some View {
        List {
            Section {
                Text(guide.name)
                    .font(.headline)
                if let note = guide.note, !note.isEmpty {
                    Text(note)
                        .foregroundStyle(.secondary)
                }
                Button("Edit Guide", systemImage: "pencil") { showEditGuide = true }
            } footer: {
                Text("\(guide.entries.count) places")
            }

            Section("Places") {
                if entries.isEmpty {
                    Text("No places in this guide yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(entries) { entry in
                        VStack(spacing: 0) {
                            Button {
                                selectedPlace = entry.place
                                isShowingPlaceDetail = true
                            } label: {
                                SavedPlaceCard(place: entry.place)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if let next = nextEntry(after: entry) {
                                PlaceConnectorRow(from: entry.place, to: next.place)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Remove", systemImage: "minus.circle") {
                                remove(entry)
                            }
                            .tint(.orange)
                        }
                    }
                    .onMove(perform: move)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }

            Section("Map") {
                ZStack {
                    GuideMapView(places: guide.orderedPlaces)
                        .allowsHitTesting(false)
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { showMap = true }
                }
                .frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .fullScreenCover(isPresented: $showMap) {
                    NavigationStack { GuideMapDetailView(places: guide.orderedPlaces) }
                }
            }
        }
        .navigationTitle("Guide")
        .navigationDestination(isPresented: $isShowingPlaceDetail) {
            if let selectedPlace {
                PlaceDetailView(place: selectedPlace)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("New Place", systemImage: "plus") { showAddPlace = true }
                    Button("Add Existing Place", systemImage: "text.badge.plus") { showAddExisting = true }
                } label: {
                    Label("Add Place", systemImage: "plus")
                }
            }
            if entries.count > 1 {
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Delete Guide", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: {
                    Label("Guide Actions", systemImage: "ellipsis.circle")
                }
            }
        }
        .alert("Couldn't Update Guide", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "Please try again.")
        }
        .confirmationDialog("Delete this guide?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Guide", role: .destructive, action: deleteGuide)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Places, photos and visit logs stay in Collection.")
        }
        .sheet(isPresented: $showEditGuide) { EditGuideView(guide: guide) }
        .sheet(isPresented: $showAddPlace) { NavigationStack { AddPlaceView(guide: guide) } }
        .sheet(isPresented: $showAddExisting) { AddExistingPlaceView(guide: guide) }
    }

    private func remove(_ entry: GuidePlace) {
        do {
            try GuideService().remove(entry, in: modelContext)
        } catch {
            errorMessage = "The place couldn't be removed from this guide. Please try again.\n\(error.localizedDescription)"
        }
    }

    private func nextEntry(after entry: GuidePlace) -> GuidePlace? {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }),
              entries.indices.contains(index + 1) else { return nil }
        return entries[index + 1]
    }

    private func move(from source: IndexSet, to destination: Int) {
        var reordered = entries
        reordered.move(fromOffsets: source, toOffset: destination)
        do {
            try GuideService().reorder(guide, entries: reordered, in: modelContext)
        } catch {
            errorMessage = "The guide order couldn't be saved. Please try again.\n\(error.localizedDescription)"
        }
    }

    private func deleteGuide() {
        do {
            try GuideService().delete(guide, in: modelContext)
            dismiss()
        } catch {
            errorMessage = "The guide couldn't be deleted. Please try again.\n\(error.localizedDescription)"
        }
    }
}

private struct AddExistingPlaceView: View {
    let guide: Guide

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SavedPlace.name) private var places: [SavedPlace]
    @State private var query = ""
    @State private var errorMessage: String?

    private var available: [SavedPlace] {
        let existing = Set(guide.entries.map(\.place.id))
        return places.filter { place in
            !existing.contains(place.id)
                && (query.isEmpty || place.name.localizedStandardContains(query)
                    || (place.sourceAnimeTitle?.localizedStandardContains(query) ?? false))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if available.isEmpty {
                    Text(places.isEmpty
                         ? "No saved places yet. Save one from Atlas or add a new place."
                         : "No matching places outside this guide.")
                        .foregroundStyle(.secondary)
                }
                ForEach(available) { place in
                    Button {
                        add(place)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(place.name)
                            if let work = place.sourceAnimeTitle, !work.isEmpty {
                                Text(work).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .searchable(text: $query, prompt: "Place or work")
            .navigationTitle("Add Existing Place")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .alert("Couldn't Add Place", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "Please try again.")
            }
        }
    }

    private func add(_ place: SavedPlace) {
        do {
            try GuideService().add(place, to: guide, in: modelContext)
            dismiss()
        } catch {
            errorMessage = "The place couldn't be added. Please try again.\n\(error.localizedDescription)"
        }
    }
}
