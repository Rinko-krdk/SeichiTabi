import SwiftUI

struct AnitabiSpotPickerView: View {
    let plan: PilgrimagePlan

    @Environment(\.dismiss) private var dismiss
    @State private var viewModel = AnitabiSpotPickerViewModel()
    @State private var selectedCandidate: AnitabiSpotCandidate?
    @State private var showAddSpot = false

    var body: some View {
        @Bindable var viewModel = viewModel
        NavigationStack {
            List {
                if let work = viewModel.work {
                    Section {
                        Button("Back to Works", systemImage: "chevron.backward") { viewModel.clearWork() }
                    }
                    Section {
                        spotRows(for: work)
                    } header: {
                        Text(work.displayTitle)
                    }
                } else {
                    Section {
                        TextField("Search anime title", text: $viewModel.searchText)
                            .submitLabel(.search)
                            .onSubmit { Task { await viewModel.searchWorks() } }
                        Button("Search Works") { Task { await viewModel.searchWorks() } }
                            .disabled(viewModel.isSearching || viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Section("Works") {
                        if viewModel.isSearching { ProgressView("Searching Bangumi…") }
                        if let error = viewModel.searchError { Text(error).foregroundStyle(.secondary) }
                        if viewModel.hasSearched && viewModel.searchResults.isEmpty {
                            Text("No works found.").foregroundStyle(.secondary)
                        }
                        ForEach(viewModel.searchResults) { work in
                            Button(work.displayTitle) { Task { await viewModel.chooseWork(work) } }
                        }
                        if viewModel.hasMore {
                            Button("Load More") { Task { await viewModel.searchWorks(loadMore: true) } }
                                .disabled(viewModel.isSearching)
                        }
                    }
                }
            }
            .navigationTitle("Choose from Anitabi")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .navigationDestination(isPresented: $showAddSpot) {
                AddSpotView(plan: plan, candidate: selectedCandidate, onSaved: { dismiss() })
            }
        }
        .onDisappear { viewModel.cancel() }
    }

    @ViewBuilder
    private func spotRows(for work: BangumiSubject) -> some View {
        switch viewModel.details {
        case .loading:
            ProgressView("Loading Anitabi spots…")
        case .failed(let error):
            Text("Couldn't load Anitabi spots. \(error)").foregroundStyle(.secondary)
            Button("Retry") { Task { await viewModel.chooseWork(work) } }
            fallbackActions(for: work)
        case .loaded(let candidates):
            if candidates.isEmpty {
                Text("No spots found for this work.").foregroundStyle(.secondary)
                fallbackActions(for: work)
            } else {
                let existingSources = Set(plan.spots.compactMap(\.anitabiSourceKey))
                ForEach(candidates) { candidate in
                    let alreadyAdded = existingSources.contains(candidate.id)
                    Button {
                        selectedCandidate = candidate
                        showAddSpot = true
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(candidate.name).foregroundStyle(.primary)
                            if alreadyAdded {
                                Text("Already in this plan").font(.caption).foregroundStyle(.secondary)
                            } else if candidate.coordinate == nil {
                                Text("Needs coordinates").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(alreadyAdded)
                }
            }
        case nil:
            EmptyView()
        }
    }

    @ViewBuilder
    private func fallbackActions(for work: BangumiSubject) -> some View {
        if let url = AnitabiSpotCandidate.workMapURL(for: work.id) {
            Link(destination: url) { Label("Open Work Map in Anitabi", systemImage: "arrow.up.right.square") }
        }
        Button("Add Manually") {
            selectedCandidate = nil
            showAddSpot = true
        }
    }
}
