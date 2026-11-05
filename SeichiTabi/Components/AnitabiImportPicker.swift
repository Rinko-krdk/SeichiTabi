import SwiftUI

struct AnitabiImportPicker: View {
    @Bindable var viewModel: ImportPlanViewModel
    var existingSources: Set<AnitabiSourceKey> = []

    private var alreadyPresentCount: Int {
        (viewModel.importedPlan?.spots ?? []).filter {
            $0.anitabiSourceKey.map { existingSources.contains($0) } ?? false
        }.count
    }

    var body: some View {
        Section("Import from Anitabi") {
            TextField("Search anime title", text: $viewModel.searchText)
                .submitLabel(.search)
                .onSubmit { Task { await viewModel.searchWorks() } }
            Button("Search Works") { Task { await viewModel.searchWorks() } }
                .disabled(viewModel.searchLoading || viewModel.isLoading)
            if viewModel.searchLoading { ProgressView("Checking works…") }
            if let error = viewModel.searchError { Text(error).foregroundStyle(.red) }
            if viewModel.searched && !viewModel.searchLoading && viewModel.searchResults.isEmpty { Text("No works with confirmed spots in these results.").foregroundStyle(.secondary) }
            ForEach(viewModel.searchResults) { item in
                VStack(alignment: .leading) {
                    Button {
                        Task { await viewModel.chooseWork(item.id, excluding: existingSources) }
                    } label: {
                        HStack {
                            if let value = item.subject.images?.common, let url = URL(string: value) {
                                AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { Color.secondary.opacity(0.1) }
                                    .frame(width: 45, height: 60).clipped()
                            }
                            VStack(alignment: .leading) {
                                Text(item.subject.name_cn?.isEmpty == false ? item.subject.name_cn! : item.subject.name)
                                Text(item.subject.name).font(.caption).foregroundStyle(.secondary)
                                if item.availability == .unknown { Text("Availability unconfirmed").font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }.disabled(viewModel.isLoading || viewModel.searchLoading)
                    if item.availability == .unknown {
                        Button("Retry availability") { Task { await viewModel.retryAvailability(item.id) } }
                    }
                }
            }
            if viewModel.hasMore { Button("Load More") { Task { await viewModel.searchWorks(loadMore: true) } }.disabled(viewModel.searchLoading) }
            TextField("Bangumi ID", text: $viewModel.subjectIDText)
                .keyboardType(.numberPad)
            Button("Find Work by ID") {
                Task { await viewModel.findWorkByID() }
            }
            .disabled(viewModel.isLoading)

            if viewModel.isLoading { ProgressView() }
            if let error = viewModel.errorMessage {
                Text(error).foregroundStyle(.red)
            }
        }

        if let plan = viewModel.importedPlan {
            Section("Choose Spots") {
                Text(plan.animeTitle).font(.headline)
                if viewModel.potentiallyIncomplete { Text("The available list may not include all spots for this work.").font(.footnote).foregroundStyle(.secondary) }
                Text("\(plan.spots.count) valid spots · \(alreadyPresentCount) already in this plan · \(viewModel.selectedSpots(excluding: existingSources).count) selected")
                    .font(.subheadline).foregroundStyle(.secondary)
                if viewModel.skippedSpotCount > 0 {
                    Text("Skipped \(viewModel.skippedSpotCount) spots with invalid coordinates or source information.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if viewModel.duplicateSpotCount > 0 {
                    Text("Skipped \(viewModel.duplicateSpotCount) repeated spots in the response.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button("Select All New Spots") { viewModel.selectAll(excluding: existingSources) }
                Button("Clear Selection") { viewModel.clearSelection() }

                ForEach(plan.spots) { spot in
                    if let key = spot.anitabiSourceKey {
                        let alreadyPresent = existingSources.contains(key)
                        Button {
                            viewModel.toggle(key, excluding: existingSources)
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: alreadyPresent ? "checkmark.circle.fill" :
                                    (viewModel.selectedSources.contains(key) ? "checkmark.circle.fill" : "circle"))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(spot.name).foregroundStyle(.primary)
                                    if !spot.address.isEmpty {
                                        Text(spot.address).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    if alreadyPresent {
                                        Text("Already in this plan").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(alreadyPresent)
                        .accessibilityLabel(spot.name)
                        .accessibilityValue(alreadyPresent ? "Already in this plan" :
                            (viewModel.selectedSources.contains(key) ? "Selected" : "Not selected"))
                    }
                }
                if viewModel.selectedSpots(excluding: existingSources).isEmpty {
                    Text(alreadyPresentCount == plan.spots.count ? "All these spots are already in this plan." : "Select at least one new spot to import.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
